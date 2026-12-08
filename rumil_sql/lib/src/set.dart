/// The `SET` statement grammar.
///
/// The rules follow the pinned `setResetStatement` alternatives that the
/// default-configuration corpus uses: `SET TIME ZONE`, `SET PATH`,
/// `SET VARIABLE`/`SET VAR`, and the `SET key[=value]` configuration escape
/// hatch. The configuration body is opaque text in the pinned grammar
/// (`SET .*?`), so it is consumed here as one raw span and validated with
/// Spark's own key/value pattern.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'lower.dart';
import 'query.dart';
import 'tokens.dart';
import 'validation.dart';

/// The `SET` statement subset.
final class SqlSetGrammar {
  /// Builds the SET grammar on [grammar]'s expression and query parsers.
  SqlSetGrammar(this.grammar);

  /// The statement grammar this SET subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// One `SET` statement.
  late final SqlGreenParser statement = sqlNode(SqlSyn.setStatement, [
    singlePart(
      _setRoleReject |
          _setPath |
          _setTimeZone |
          _setVariable |
          _quotedConfig |
          _setConfig,
    ),
  ]);

  /// `SET ROLE ...` is a pinned failure alternative.
  late final SqlGreenParser _setRoleReject = _setCommand
      .thenSkip(_keyword('role'))
      .thenSkip(_rawRun)
      .flatMap((_) => _rejected('SET ROLE is not supported'));

  /// `SET "key" [= `value`]`.
  late final SqlGreenParser _quotedConfig = sqlNode(SqlSyn.setConfig, [
    singlePart(_setCommand),
    singlePart(_quotedConfigBody),
  ]);

  late final SqlGreenParser _quotedConfigBody = sqlNode(SqlSyn.setConfigBody, [
    singlePart(configKey),
    optionalListPart(
      greenSeq([singlePart(symbolToken('=')), singlePart(configValue)]),
    ),
  ]);

  /// `quotedIdentifier` in a SET configuration key.
  late final SqlGreenParser configKey = doubleQuotedStringToken();

  /// `backQuotedIdentifier` in a SET configuration value.
  late final SqlGreenParser configValue = backQuotedIdentifierToken();

  late final SqlGreenParser _setCommand = _keyword('set');

  // ---- SET VARIABLE / SET VAR ----

  /// `SET VARIABLE|VAR name = expression, ...` or
  /// `SET VARIABLE|VAR (name, ...) = (query)`.
  late final SqlGreenParser _setVariable = _assignmentForm | _variableRow;

  late final SqlGreenParser _variableKeyword =
      _keyword('variable') | _keyword('var');

  late final SqlGreenParser _assignmentForm = sqlNode(SqlSyn.setVariable, [
    singlePart(_setCommand),
    singlePart(_variableKeyword),
    singlePart(_assignmentList),
  ]);

  late final SqlGreenParser _assignmentList = sqlNode(
    SqlSyn.setAssignmentList,
    [
      singlePart(_assignment),
      manyParts(pairParts(symbolToken(','), _assignment)),
    ],
  );

  late final SqlGreenParser _assignment = sqlNode(SqlSyn.setAssignment, [
    singlePart(grammar.ddl.objectName),
    singlePart(symbolToken('=')),
    singlePart(expressions.expression),
  ]);

  late final SqlGreenParser _variableRow = sqlNode(SqlSyn.setVariable, [
    singlePart(_setCommand),
    singlePart(_variableKeyword),
    singlePart(symbolToken('(')),
    singlePart(_variableTargets),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    singlePart(symbolToken('=')),
    singlePart(symbolToken('(')),
    singlePart(grammar.query),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenParser _variableTargets =
      sqlNode(SqlSyn.setVariableTargets, [
        singlePart(grammar.ddl.objectName),
        manyParts(pairParts(symbolToken(','), grammar.ddl.objectName)),
      ]);

  // ---- SET PATH ----

  /// `SET PATH = element (',' element)*`.
  late final SqlGreenParser _setPath = sqlNode(SqlSyn.setPath, [
    singlePart(_setCommand),
    singlePart(_keyword('path')),
    singlePart(symbolToken('=')),
    singlePart(_pathElement),
    manyParts(pairParts(symbolToken(','), _pathElement)),
  ]).flatMap(_validatePath);

  late final SqlGreenParser _pathElement = sqlNode(SqlSyn.setPathElement, [
    singlePart(_pathSpecial | grammar.ddl.objectName),
  ]);

  late final SqlGreenParser _pathSpecial =
      _keyword('default_path') |
      _keyword('system_path') |
      _keyword('path') |
      _keyword('current_database') |
      _keyword('current_schema');

  Parser<ParseError, SqlGreen> _validatePath(SqlGreen green) {
    for (final child in childrenOf(green)) {
      if (syntaxKindOf(child) != SqlSyn.setPathElement) continue;
      final innerChildren = childrenOf(child);
      if (innerChildren.isEmpty) return _rejected('empty path element');
      final inner = innerChildren.first;
      if (_isPathSpecial(inner)) continue;
      if (_pathParts(inner) < 2) {
        return _rejected('SET PATH schema requires a catalog and a schema');
      }
    }
    return succeed<ParseError, SqlGreen>(green);
  }

  bool _isPathSpecial(SqlGreen green) {
    for (final word in const [
      'default_path',
      'system_path',
      'path',
      'current_database',
      'current_schema',
    ]) {
      if (isKeyword(green, word)) return true;
    }
    return false;
  }

  int _pathParts(SqlGreen green) {
    if (syntaxKindOf(green) != SqlSyn.qualifiedName) {
      // `IDENTIFIER('a.b')` is one part unless the literal itself splits.
      final inner = _identifierLiteString(green);
      return inner == null
          ? 1
          : inner.split('.').where((p) => p.isNotEmpty).length;
    }
    var parts = 0;
    for (final child in childrenOf(green)) {
      if (syntaxKindOf(child) == SqlSyn.identifierName) parts++;
    }
    return parts;
  }

  String? _identifierLiteString(SqlGreen green) {
    if (syntaxKindOf(green) != SqlSyn.identifierLiteName) return null;
    for (final child in childrenOf(green)) {
      if (syntaxKindOf(child) != SqlSyn.stringLiteral) continue;
      final raw = firstTextOfKind(childrenOf(child), SqlTok.string);
      return raw == null ? null : decodeStringLiteral(raw);
    }
    return null;
  }

  // ---- SET TIME ZONE ----

  /// `SET TIME ZONE (INTERVAL ... | 'zone' | LOCAL)`.
  late final SqlGreenParser _setTimeZone = sqlNode(SqlSyn.setTimeZone, [
    singlePart(_setCommand),
    singlePart(_keyword('time')),
    singlePart(_keyword('zone')),
    singlePart(_timeZoneValue),
  ]).flatMap(_validateTimeZone);

  late final SqlGreenParser _timeZoneValue =
      _keyword('local') | expressions.expression;

  Parser<ParseError, SqlGreen> _validateTimeZone(SqlGreen green) {
    for (final child in childrenOf(green)) {
      if (isKeyword(child, 'local')) {
        return succeed<ParseError, SqlGreen>(green);
      }
      final kind = syntaxKindOf(child);
      if (kind == SqlSyn.stringLiteral) {
        return succeed<ParseError, SqlGreen>(green);
      }
      if (kind == SqlSyn.intervalLiteral) {
        final reason = validateTimeZoneInterval(GreenNodeOps.toSource(child));
        if (reason != null) return _rejected(reason);
        return succeed<ParseError, SqlGreen>(green);
      }
    }
    return _rejected('SET TIME ZONE requires a zone or an interval');
  }

  // ---- SET key[=value] ----

  /// The `SET .*?` escape hatch. It refuses to start with a structured form,
  /// which keeps `SET PATH`, `SET TIME ZONE`, and `SET VARIABLE` committed to
  /// their rules.
  late final SqlGreenParser _setConfig = _atStructuredSet
      .flatMap(
        (structured) =>
            structured
                ? failure<ParseError, SqlGreen>(
                  CustomError('SET structured form', Location.zero),
                )
                : _configNode,
      )
      .flatMap(_validateConfig);

  late final SqlGreenParser _configNode = sqlNode(SqlSyn.setConfig, [
    singlePart(_setCommand),
    singlePart(_configBody),
  ]);

  late final SqlGreenParser _configBody = sqlNode(SqlSyn.setConfigBody, [
    singlePart(_rawText),
  ]);

  late final Parser<ParseError, SqlGreen> _rawText = _rawRun.map(
    (text) => GreenToken<SqlTok, SqlSyn>(SqlTok.raw, text),
  );

  late final Parser<ParseError, String> _rawRun =
      satisfy((char) => char != ';', 'configuration character').many.capture;

  late final Parser<ParseError, bool> _atStructuredSet =
      _keyword('set').thenSkip(_structuredStart).lookAhead.map((_) => true) |
      succeed<ParseError, bool>(false);

  late final Parser<ParseError, SqlGreen> _structuredStart =
      _keyword('path') |
      (_keyword('time').thenSkip(_keyword('zone'))) |
      _keyword('variable') |
      _keyword('var');

  Parser<ParseError, SqlGreen> _validateConfig(SqlGreen green) {
    final body = firstOfKind(childrenOf(green), SqlSyn.setConfigBody);
    if (body == null) return _rejected('missing SET configuration');
    for (final child in childrenOf(body)) {
      final token = significantToken(child);
      if (token == null || token.kind != SqlTok.raw) continue;
      final reason = validateSetConfiguration(token.text);
      if (reason != null) return _rejected(reason);
      return succeed<ParseError, SqlGreen>(green);
    }
    return _rejected('missing SET configuration');
  }

  /// Spark's `visitSetConfiguration` key and value patterns.
  static final RegExp _configKeyValue = RegExp(
    r'^([a-zA-Z_\d.:]+)\s*=([^;]*)$',
  );
  static final RegExp _configKey = RegExp(r'^([a-zA-Z_\d.:]+)\s*$');

  /// Validates the raw body of a `SET` configuration statement.
  static Reason validateSetConfiguration(String raw) {
    final text = raw.trim().replaceAll(RegExp(r';+$'), '');
    if (text.isEmpty || text == '-v') return null;
    if (_configKeyValue.hasMatch(text)) return null;
    if (_configKey.hasMatch(text)) return null;
    return 'unexpected SET configuration';
  }

  /// Validates the raw body of a `RESET` statement.
  ///
  /// Spark's `visitResetConfiguration` accepts a bare `RESET` or one
  /// configuration key, and rejects anything else.
  static Reason validateResetConfiguration(String raw) {
    final text = raw.trim().replaceAll(RegExp(r';+$'), '');
    if (text.isEmpty) return null;
    if (_configKey.hasMatch(text)) return null;
    return 'unexpected RESET configuration';
  }

  Parser<ParseError, SqlGreen> _rejected(String reason) =>
      failure<ParseError, SqlGreen>(
        CustomError(reason, Location.zero),
      ).expect(reason);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
