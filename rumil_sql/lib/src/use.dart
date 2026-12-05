/// The `USE` statement grammar.
///
/// The rule follows the pinned `use` and `useNamespace` alternatives:
/// `USE identifierReference` and `USE (NAMESPACE | DATABASE | SCHEMA)
/// identifierReference`. The namespace word is consumed only when a name
/// follows, so `USE schema` names a database called `schema`. A
/// double-quoted namespace name is not an identifier in the default keyword
/// mode and stays rejected.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'lower.dart';
import 'query.dart';
import 'tokens.dart';

/// The `USE` subset.
final class SqlUseGrammar {
  /// Builds the USE grammar on [grammar]'s name parser.
  SqlUseGrammar(this.grammar);

  /// The statement grammar this USE subset is attached to.
  final SqlGrammar grammar;

  /// `USE [NAMESPACE | DATABASE | SCHEMA] name`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.use, [
    singlePart(_keyword('use')),
    optionalPart(_namespaceKeyword),
    singlePart(grammar.ddl.objectName),
  ]).flatMap(_validateName);

  /// Reject an unquoted name part that is not an ANSI identifier.
  ///
  /// Spark's lexer accepts Unicode letters and digits in `IDENTIFIER`, then
  /// `exitUnquotedIdentifier` narrows an unquoted name to the ANSI rule. The
  /// parser-suite `USE` cases depend on that rejection.
  Parser<ParseError, SqlGreen> _validateName(SqlGreen green) {
    for (final child in childrenOf(green)) {
      if (syntaxKindOf(child) != SqlSyn.qualifiedName) continue;
      for (final part in childrenOf(child)) {
        if (syntaxKindOf(part) != SqlSyn.identifierName) continue;
        final raw = firstTextOfKind(childrenOf(part), SqlTok.identifier);
        if (raw == null || raw.startsWith('`')) continue;
        if (!_ansiIdentifier.hasMatch(raw)) {
          return _rejected('invalid unquoted identifier "$raw"');
        }
      }
    }
    return succeed<ParseError, SqlGreen>(green);
  }

  static final RegExp _ansiIdentifier = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  Parser<ParseError, SqlGreen> _rejected(String reason) =>
      failure<ParseError, SqlGreen>(
        CustomError(reason, Location.zero),
      ).expect(reason);

  /// The namespace word when a name follows it.
  late final SqlGreenParser _namespaceKeyword = (_keyword('namespace') |
          _keyword('database') |
          _keyword('schema'))
      .flatMap(
        (green) => _nameAhead.flatMap(
          (ahead) =>
              ahead
                  ? succeed<ParseError, SqlGreen>(green)
                  : failure<ParseError, SqlGreen>(
                    CustomError('USE namespace name', Location.zero),
                  ),
        ),
      );

  late final Parser<ParseError, bool> _nameAhead =
      grammar.ddl.objectName.lookAhead.map((_) => true) |
      succeed<ParseError, bool>(false);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
