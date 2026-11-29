/// Query grammar for the Spark SQL subset.
///
/// One SELECT statement per input, with the clause set in `SPIKE.md`:
///
/// ```text
/// query    := SELECT [ALL | DISTINCT] item (',' item)* [FROM relation]
///               [WHERE expr] [GROUP BY expr (',' expr)*]
///               [HAVING expr] [ORDER BY orderItem (',' orderItem)*]
///               [LIMIT (ALL | expr)]
/// item     := '*' | qualifiedName '.' '*' | expr [[AS] alias]
/// relation := qualifiedName [[AS] alias] | '(' query ')' [[AS] alias]
/// ```
///
/// Recovery has two boundaries. A select item or function argument that
/// fails is skipped to the next `,` `)` `;` or clause keyword and wrapped in
/// a [GreenUnexpected] (see `SqlExpressions.recoveryParser`). Anything left
/// after the statement, including a `;`, is skipped to end of input and
/// reported the same way, so a `Partial` parse always reproduces its input
/// exactly.
library;

import 'package:rumil/rumil.dart';

import 'ast.dart';
import 'expression.dart';
import 'lexer.dart';
import 'tokens.dart';

/// The statement-level grammar for one dialect.
///
/// Build once per dialect and reuse: constructing the parsers allocates the
/// whole grammar, and the parsers are immutable after construction.
final class SqlGrammar {
  /// Builds the grammar for [dialect].
  SqlGrammar(this.dialect) : expressions = SqlExpressions(dialect);

  /// The dialect this grammar was built for. No rule diverges between
  /// [SqlDialect.spark] and [SqlDialect.databricks] in this increment.
  final SqlDialect dialect;

  /// The expression grammar used by this statement grammar.
  final SqlExpressions expressions;

  /// One statement and the trailing input, if any.
  late final SqlGreenParser document = sqlNode(SqlSyn.document, [
    singlePart(query),
    optionalPart(symbolToken(';')),
    singlePart(
      syncUntil<SqlTok, SqlSyn>(eofToken(), const <String>{}, SqlTok.error),
    ),
  ]);

  /// A SELECT statement, including its clause list.
  late final SqlGreenParser query = sqlNode(SqlSyn.statement, [
    singlePart(selectClause),
    optionalPart(fromClause),
    optionalPart(whereClause),
    optionalPart(groupByClause),
    optionalPart(havingClause),
    optionalPart(orderByClause),
    optionalPart(limitClause),
  ]);

  /// `SELECT [ALL | DISTINCT] item, ...`
  late final SqlGreenParser selectClause = sqlNode(SqlSyn.selectClause, [
    singlePart(_keyword('select')),
    optionalPart(_keyword('distinct') | _keyword('all')),
    selectItems,
  ]);

  /// The select list, with per-item recovery at clause boundaries.
  late final SqlGreenListParser selectItems = greenSeq([
    singlePart(expressions.recovering(selectItem)),
    manyParts(pairParts(symbolToken(','), expressions.recovering(selectItem))),
  ]);

  /// One select item: `*`, `qualifier.*`, or an expression with a
  /// optional alias.
  late final SqlGreenParser selectItem =
      sqlNode(SqlSyn.selectItem, [
        singlePart(expressions.starExpressionParser),
      ]) |
      sqlNode(SqlSyn.selectItem, [
        singlePart(expressions.expression),
        optionalPart(expressions.aliasParser),
      ]);

  /// `FROM relation`
  late final SqlGreenParser fromClause = sqlNode(SqlSyn.fromClause, [
    singlePart(_keyword('from')),
    singlePart(relation),
  ]);

  /// A parenthesized query or a dotted table name, each with an optional
  /// alias.
  late final SqlGreenParser relation =
      sqlNode(SqlSyn.relation, [
        singlePart(symbolToken('(')),
        singlePart(defer(() => query)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        optionalPart(expressions.aliasParser),
      ]) |
      sqlNode(SqlSyn.relation, [
        singlePart(expressions.qualifiedNameParser),
        optionalPart(expressions.aliasParser),
      ]);

  /// `WHERE expr`
  late final SqlGreenParser whereClause = sqlNode(SqlSyn.whereClause, [
    singlePart(_keyword('where')),
    singlePart(expressions.expression),
  ]);

  /// `GROUP BY expr, ...`
  late final SqlGreenParser groupByClause = sqlNode(SqlSyn.groupByClause, [
    singlePart(_keyword('group')),
    singlePart(_keyword('by')),
    expressions.expressionListParser,
  ]);

  /// `HAVING expr`
  late final SqlGreenParser havingClause = sqlNode(SqlSyn.havingClause, [
    singlePart(_keyword('having')),
    singlePart(expressions.expression),
  ]);

  /// `ORDER BY sortItem, ...`
  late final SqlGreenParser orderByClause = sqlNode(SqlSyn.orderByClause, [
    singlePart(_keyword('order')),
    singlePart(_keyword('by')),
    expressions.sortKeyListParser,
  ]);

  /// `LIMIT ALL` or `LIMIT expr`
  late final SqlGreenParser limitClause =
      sqlNode(SqlSyn.limitClause, [
        singlePart(_keyword('limit')),
        singlePart(_keyword('all')),
      ]) |
      sqlNode(SqlSyn.limitClause, [
        singlePart(_keyword('limit')),
        singlePart(expressions.expression),
      ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
