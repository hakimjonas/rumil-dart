/// The `DECLARE` variable grammar.
///
/// The rule follows the pinned `createVariable` alternative:
/// `DECLARE (OR REPLACE)? variable? identifierReference (',' ...)* dataType?
/// variableDefaultExpression?`. The cursor and handler alternatives are out
/// of scope. Spark's builder requires a type or an initializer, which the
/// parse-time check enforces.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'lower.dart';
import 'query.dart';
import 'tokens.dart';

/// The `DECLARE` variable subset.
final class SqlDeclareGrammar {
  /// Builds the DECLARE grammar on [grammar]'s name, type, and expression
  /// parsers.
  SqlDeclareGrammar(this.grammar);

  /// The statement grammar this DECLARE subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// `DECLARE [OR REPLACE] [VARIABLE | VAR] name [, ...] [type] [initializer]`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.declare, [
    singlePart(_keyword('declare')),
    optionalListPart(
      greenSeq([singlePart(_keyword('or')), singlePart(_keyword('replace'))]),
    ),
    optionalPart(_variableKeyword),
    singlePart(grammar.ddl.objectName),
    manyParts(pairParts(symbolToken(','), grammar.ddl.objectName)),
    optionalPart(_optionalType),
    optionalPart(_defaultClause),
  ]).flatMap(_validate);

  /// `VARIABLE` or `VAR` when a name follows, so a variable named `var` is
  /// still a name.
  late final SqlGreenParser _variableKeyword =
      (_keyword('variable') | _keyword('var')).flatMap(
        (green) => _nameAhead.flatMap(
          (ahead) =>
              ahead
                  ? succeed<ParseError, SqlGreen>(green)
                  : failure<ParseError, SqlGreen>(
                    CustomError('declare variable name', Location.zero),
                  ),
        ),
      );

  late final Parser<ParseError, bool> _nameAhead =
      grammar.ddl.objectName.lookAhead.map((_) => true) |
      succeed<ParseError, bool>(false);

  /// The type, or a zero-width failure when an initializer starts next.
  late final SqlGreenParser _optionalType = _atInitializer.flatMap(
    (atInitializer) =>
        atInitializer
            ? failure<ParseError, SqlGreen>(
              CustomError('declare type', Location.zero),
            )
            : expressions.typeNameParser,
  );

  late final Parser<ParseError, bool> _atInitializer =
      (_keyword('default') | symbolToken('=')).lookAhead.map((_) => true) |
      succeed<ParseError, bool>(false);

  /// `(DEFAULT | =) expression`.
  late final SqlGreenParser _defaultClause = sqlNode(SqlSyn.declareDefault, [
    singlePart(_keyword('default') | symbolToken('=')),
    singlePart(expressions.expression),
  ]);

  Parser<ParseError, SqlGreen> _validate(SqlGreen green) {
    final children = childrenOf(green);
    final hasType = firstOfKind(children, SqlSyn.typeName) != null;
    final hasInitializer = firstOfKind(children, SqlSyn.declareDefault) != null;
    if (!hasType && !hasInitializer) {
      return _rejected('DECLARE requires a type or an initializer');
    }
    return succeed<ParseError, SqlGreen>(green);
  }

  Parser<ParseError, SqlGreen> _rejected(String reason) =>
      failure<ParseError, SqlGreen>(
        CustomError(reason, Location.zero),
      ).expect(reason);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
