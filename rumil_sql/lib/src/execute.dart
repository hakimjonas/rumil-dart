/// The `EXECUTE IMMEDIATE` statement grammar.
///
/// The rule follows the pinned `executeImmediate` alternative:
/// `EXECUTE IMMEDIATE queryParam=expression
/// (INTO targetVariable=multipartIdentifierList)? executeImmediateUsing?`,
/// with `executeImmediateUsing` spelling either `USING (namedExpressionSeq)`
/// or `USING namedExpressionSeq`. A duplicate `USING` alias is rejected at
/// parse time, matching Spark's analysis error
/// `EXEC_IMMEDIATE_DUPLICATE_ARGUMENT_ALIASES`; mixed named and positional
/// arguments stay accepted.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'lower.dart';
import 'query.dart';
import 'tokens.dart';

/// The `EXECUTE IMMEDIATE` subset.
final class SqlExecuteImmediateGrammar {
  /// Builds the execute-immediate grammar on [grammar]'s expression parser.
  SqlExecuteImmediateGrammar(this.grammar);

  /// The statement grammar this execute-immediate subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// `EXECUTE IMMEDIATE expression [INTO name, ...] [USING (...)]`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.executeImmediate, [
    singlePart(_keyword('execute')),
    singlePart(_keyword('immediate')),
    singlePart(expressions.expression),
    optionalPart(_into),
    optionalPart(_using),
  ]).flatMap((green) => _validated(green, _validateUsing(green)));

  /// `INTO name, ...`.
  late final SqlGreenParser _into = sqlNode(SqlSyn.executeImmediateInto, [
    singlePart(_keyword('into')),
    singlePart(_targetVariable),
    manyParts(pairParts(symbolToken(','), _targetVariable)),
  ]);

  late final SqlGreenParser _targetVariable = expressions.qualifiedNameParser;

  /// `USING (...)` or `USING ...`.
  late final SqlGreenParser _using = sqlNode(SqlSyn.executeImmediateUsing, [
    singlePart(_keyword('using')),
    singlePart(_usingArguments),
  ]);

  /// The parenthesized form is tried first so `USING (a, b)` is a two-argument
  /// list, not a row-constructor expression.
  late final SqlGreenParser _usingArguments = _parenthesized | _bare;

  late final SqlGreenParser _parenthesized = greenSeq([
    singlePart(symbolToken('(')),
    _namedExpressionSeq,
    singlePart(symbolToken(')')),
  ]).map<GreenNode<SqlTok, SqlSyn>>(
    (children) =>
        GreenTree<SqlTok, SqlSyn>(SqlSyn.executeImmediateArguments, children),
  );

  late final SqlGreenParser _bare = sqlNode(SqlSyn.executeImmediateArguments, [
    _namedExpressionSeq,
  ]);

  late final SqlGreenListParser _namedExpressionSeq = greenSeq([
    singlePart(expressions.namedExpressionParser),
    manyParts(pairParts(symbolToken(','), expressions.namedExpressionParser)),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);

  /// Rejects a repeated non-null `USING` alias.
  String? _validateUsing(SqlGreen green) {
    final using = firstOfKind(childrenOf(green), SqlSyn.executeImmediateUsing);
    if (using == null) return null;
    final arguments = firstOfKind(
      childrenOf(using),
      SqlSyn.executeImmediateArguments,
    );
    if (arguments == null) return null;
    final seen = <String>{};
    for (final child in childrenOf(arguments)) {
      if (syntaxKindOf(child) != SqlSyn.namedExpression) continue;
      final alias = _aliasOf(child);
      if (alias == null) continue;
      if (!seen.add(alias.toLowerCase())) {
        return 'duplicate EXECUTE IMMEDIATE argument alias "$alias"';
      }
    }
    return null;
  }

  /// The decoded alias of a [SqlSyn.namedExpression], or null.
  String? _aliasOf(SqlGreen namedExpression) {
    final alias = firstOfKind(childrenOf(namedExpression), SqlSyn.alias);
    if (alias == null) return null;
    final aliasChildren = childrenOf(alias);
    final nameNode = firstOfKind(aliasChildren, SqlSyn.identifierName);
    if (nameNode != null) {
      final nameChildren = childrenOf(nameNode);
      final literal = firstTextOfKind(nameChildren, SqlTok.string);
      if (literal != null) return decodeStringLiteral(literal);
      final identifier = firstTextOfKind(nameChildren, SqlTok.identifier);
      return identifier == null ? null : decodeIdentifier(identifier);
    }
    final identifier = firstTextOfKind(aliasChildren, SqlTok.identifier);
    return identifier == null ? null : decodeIdentifier(identifier);
  }
}

/// Wraps [green] in a located failure when [reason] is not null.
Parser<ParseError, SqlGreen> _validated(SqlGreen green, String? reason) {
  if (reason == null) return succeed<ParseError, SqlGreen>(green);
  return failure<ParseError, SqlGreen>(
    CustomError(reason, Location.zero),
  ).expect(reason);
}
