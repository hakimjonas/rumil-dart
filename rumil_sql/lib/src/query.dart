/// Query grammar for the Spark SQL subset.
///
/// One query per input, with the clause set in `SPIKE.md`:
///
/// ```text
/// query    := queryBody [ORDER BY orderItem (',' orderItem)*]
///               [LIMIT (ALL | expr)]
/// queryBody:= queryPrimary
///           | queryBody (UNION | EXCEPT | MINUS) [ALL | DISTINCT] queryBody
///           | queryBody INTERSECT [ALL | DISTINCT] queryBody
/// queryPrimary := SELECT [ALL | DISTINCT] item (',' item)* [FROM relation]
///                    [WHERE expr] [GROUP BY expr (',' expr)*] [HAVING expr]
///               | TABLE name
///               | VALUES expression (',' expression)* [tableAlias]
///               | '(' query ')'
/// item     := '*' | qualifiedName '.' '*' | expr [[AS] alias]
/// relation := qualifiedName [[AS] alias] | '(' query ')' [[AS] alias]
/// ```
///
/// `INTERSECT` binds tighter than `UNION`/`EXCEPT`; the lower level is
/// left-associative. The legacy precedence configuration is out of scope.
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
import 'validation.dart';

/// The statement-level grammar for one dialect.
///
/// Build once per dialect and reuse: constructing the parsers allocates the
/// whole grammar, and the parsers are immutable after construction.
final class SqlGrammar {
  /// Builds the grammar for [dialect].
  SqlGrammar(this.dialect) {
    expressions = SqlExpressions(dialect, () => query);
  }

  /// The dialect this grammar was built for. No rule diverges between
  /// [SqlDialect.spark] and [SqlDialect.databricks] in this increment.
  final SqlDialect dialect;

  /// The expression grammar used by this statement grammar.
  late final SqlExpressions expressions;

  /// One statement and the trailing input, if any.
  late final SqlGreenParser document = sqlNode(SqlSyn.document, [
    singlePart(query),
    optionalPart(symbolToken(';')),
    singlePart(
      syncUntil<SqlTok, SqlSyn>(eofToken(), const <String>{}, SqlTok.error),
    ),
  ]);

  /// A query: a query body and the query-level organization.
  late final SqlGreenParser query = sqlNode(SqlSyn.query, [
    singlePart(queryBody),
    singlePart(queryOrganization),
  ]);

  /// The query body: set operations over query primaries.
  late final SqlGreenParser queryBody = _setOpChain(_intersectTerm, const [
    'union',
    'except',
    'minus',
  ], _intersectTerm);

  /// `INTERSECT` binds tighter than `UNION` and `EXCEPT`.
  late final SqlGreenParser _intersectTerm = _setOpChain(queryPrimary, const [
    'intersect',
  ], queryPrimary);

  /// A SELECT, `TABLE name`, inline table, or parenthesized query.
  late final SqlGreenParser queryPrimary =
      selectBody | tableQuery | _inlineTable | parenQuery;

  /// A SELECT body, without the query-level organization.
  late final SqlGreenParser selectBody = sqlNode(SqlSyn.statement, [
    singlePart(selectClause),
    optionalPart(fromClause),
    optionalPart(whereClause),
    optionalPart(groupByClause),
    optionalPart(havingClause),
  ]);

  /// `ORDER BY ...` and `LIMIT ...` at the query level.
  late final SqlGreenParser queryOrganization = sqlNode(
    SqlSyn.queryOrganization,
    [optionalPart(orderByClause), optionalPart(limitClause)],
  );

  /// `TABLE name`.
  late final SqlGreenParser tableQuery = sqlNode(SqlSyn.tableQuery, [
    singlePart(_keyword('table')),
    singlePart(expressions.qualifiedNameParser),
  ]);

  /// `( query )`, with the nested query's own organization.
  late final SqlGreenParser parenQuery = sqlNode(SqlSyn.parenQuery, [
    singlePart(symbolToken('(')),
    singlePart(defer<ParseError, SqlGreen>(() => query)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  SqlGreenParser _setOpChain(
    SqlGreenParser operand,
    List<String> words,
    SqlGreenParser right,
  ) => operand.flatMap(
    (first) => _setOpTail(words, right).many.map((tails) {
      var node = first;
      for (final tail in tails) {
        node = tail(node);
      }
      return node;
    }),
  );

  Parser<ParseError, SqlGreen Function(SqlGreen)> _setOpTail(
    List<String> words,
    SqlGreenParser right,
  ) {
    SqlGreenParser? operator;
    for (final word in words) {
      final branch = _keyword(word);
      operator = operator == null ? branch : operator | branch;
    }
    return operator!
        .zip(_setQuantifier.optional)
        .flatMap(
          (pair) => right.map(
            (rhs) =>
                (SqlGreen left) => GreenTree<SqlTok, SqlSyn>(
                  SqlSyn.setOperation,
                  [left, pair.$1, if (pair.$2 != null) pair.$2!, rhs],
                ),
          ),
        );
  }

  SqlGreenParser get _setQuantifier => _keyword('all') | _keyword('distinct');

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
  late final SqlGreenParser selectItem = (sqlNode(SqlSyn.selectItem, [
            singlePart(expressions.starExpressionParser),
          ]) |
          sqlNode(SqlSyn.selectItem, [
            singlePart(expressions.expression),
            optionalPart(expressions.aliasParser),
          ]))
      .flatMap(
        (green) => _validated(
          green,
          validateSignedNumericLiteral(GreenNodeOps.toSource(green)),
        ),
      );

  /// `FROM relation, relation, ...`
  late final SqlGreenParser fromClause = sqlNode(SqlSyn.fromClause, [
    singlePart(_keyword('from')),
    singlePart(relationList),
  ]);

  /// One or more relations separated by commas.
  late final SqlGreenParser relationList = sqlNode(SqlSyn.relationList, [
    singlePart(relation),
    manyParts(pairParts(symbolToken(','), relation)),
  ]);

  /// `LATERAL? relationPrimary joinRelation*`
  late final SqlGreenParser relation = sqlNode(SqlSyn.relation, [
    optionalPart(_keyword('lateral')),
    singlePart(relationPrimary),
    manyParts(singlePart(joinRelation)),
  ]);

  /// A table, subquery, parenthesized relation, inline table, or table
  /// function.
  late final SqlGreenParser relationPrimary =
      _inlineTablePrimary |
      _tableFunctionPrimary |
      _subqueryPrimary |
      _parenRelationPrimary |
      _tablePrimary;

  late final SqlGreenParser _inlineTablePrimary = sqlNode(
    SqlSyn.relationPrimary,
    [singlePart(_inlineTable)],
  );

  late final SqlGreenParser _tableFunctionPrimary = sqlNode(
    SqlSyn.relationPrimary,
    [singlePart(_tableFunction)],
  );

  late final SqlGreenParser _subqueryPrimary = sqlNode(SqlSyn.relationPrimary, [
    singlePart(symbolToken('(')),
    singlePart(defer(() => query)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    optionalPart(tableAliasParser),
  ]);

  late final SqlGreenParser _parenRelationPrimary =
      sqlNode(SqlSyn.relationPrimary, [
        singlePart(symbolToken('(')),
        singlePart(defer(() => relation)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        optionalPart(tableAliasParser),
      ]);

  late final SqlGreenParser _tablePrimary = sqlNode(SqlSyn.relationPrimary, [
    singlePart(expressions.qualifiedNameParser),
    optionalPart(tableAliasParser),
  ]);

  /// `VALUES expr, expr, ... [alias]`
  late final SqlGreenParser _inlineTable = sqlNode(SqlSyn.inlineTable, [
    singlePart(_keyword('values')),
    singlePart(_inlineRow),
    manyParts(pairParts(symbolToken(','), _inlineRow)),
    optionalPart(tableAliasParser),
  ]).flatMap((green) {
    final widths = <int>[];
    int? aliasWidth;
    final children =
        green is GreenTree<SqlTok, SqlSyn>
            ? green.children
            : const <GreenNode<SqlTok, SqlSyn>>[];
    for (final child in children) {
      if (child is GreenTree<SqlTok, SqlSyn>) {
        if (child.kind == SqlSyn.inlineRow) {
          widths.add(_inlineRowWidth(child));
        } else if (child.kind == SqlSyn.tableAlias) {
          aliasWidth = _aliasWidth(child);
        }
      }
    }
    return _validated(green, validateInlineTable(widths, aliasWidth));
  });

  /// One inline-table row: `(expr, ...)` or a single expression.
  late final SqlGreenParser _inlineRow =
      sqlNode(SqlSyn.inlineRow, [
        singlePart(symbolToken('(')),
        singlePart(expressions.expression),
        manyParts(pairParts(symbolToken(','), expressions.expression)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.inlineRow, [singlePart(expressions.expression)]);

  /// A table-valued function call with an optional alias.
  late final SqlGreenParser _tableFunction = sqlNode(SqlSyn.tableFunction, [
    singlePart(expressions.qualifiedNameParser),
    singlePart(symbolToken('(')),
    optionalPart(
      sqlNode(SqlSyn.functionArgs, [
        optionalListPart(expressions.expressionListParser),
      ]),
    ),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    optionalPart(tableAliasParser),
  ]);

  /// `LK? JOIN LATERAL? relationPrimary [joinCriteria]`
  late final SqlGreenParser joinRelation = sqlNode(SqlSyn.join, [
    optionalPart(_keyword('natural')),
    singlePart(joinType),
    singlePart(_keyword('join')),
    optionalPart(_keyword('lateral')),
    singlePart(relationPrimary),
    optionalPart(joinCriteria),
  ]).flatMap((green) {
    var natural = false;
    var lateral = false;
    var using = false;
    final children =
        green is GreenTree<SqlTok, SqlSyn>
            ? green.children
            : const <GreenNode<SqlTok, SqlSyn>>[];
    for (final child in children) {
      final text = significantText(child)?.toLowerCase();
      if (text == 'natural') natural = true;
      if (text == 'lateral') lateral = true;
      if (child is GreenTree<SqlTok, SqlSyn> &&
          child.kind == SqlSyn.joinCriteria &&
          _containsKeyword(child, 'using')) {
        using = true;
      }
    }
    return _validated(
      green,
      validateLateralJoin(natural: natural, lateral: lateral, using: using),
    );
  });

  /// `CROSS`, `INNER`, `LEFT [OUTER | SEMI | ANTI]`, `RIGHT [OUTER]`,
  /// `FULL [OUTER]`, bare `SEMI`/`ANTI`, or empty.
  late final SqlGreenParser joinType = sqlNode(SqlSyn.joinType, [
    _joinTypeParts,
  ]);

  late final Parser<ParseError, List<SqlGreen>> _joinTypeParts =
      _keywords(['cross']) |
      _keywords(['inner']) |
      _keywords(['left', 'outer']) |
      _keywords(['left', 'semi']) |
      _keywords(['left', 'anti']) |
      _keywords(['left']) |
      _keywords(['right', 'outer']) |
      _keywords(['right']) |
      _keywords(['full', 'outer']) |
      _keywords(['full']) |
      _keywords(['semi']) |
      _keywords(['anti']) |
      succeed<ParseError, List<SqlGreen>>(const []);

  /// `ON expr` or `USING (name, ...)`.
  late final SqlGreenParser joinCriteria =
      sqlNode(SqlSyn.joinCriteria, [
        singlePart(_keyword('on')),
        singlePart(expressions.expression),
      ]) |
      sqlNode(SqlSyn.joinCriteria, [
        singlePart(_keyword('using')),
        singlePart(columnList),
      ]);

  /// `AS? alias [(column, ...)]`
  ///
  /// `AS` disambiguates, so it accepts any strict identifier, including
  /// nonReserved words such as `partition`. An implicit alias also stops at
  /// the clause words in [aliasStopWords].
  late final SqlGreenParser tableAliasParser =
      sqlNode(SqlSyn.tableAlias, [
        singlePart(_keyword('as')),
        singlePart(strictIdentifierToken()),
        optionalPart(columnList),
      ]) |
      sqlNode(SqlSyn.tableAlias, [
        singlePart(_implicitTableAliasName),
        optionalPart(columnList),
      ]);

  /// A table alias name without `AS`: strict, and not a clause word.
  late final SqlGreenParser _implicitTableAliasName = strictIdentifierToken()
      .flatMap((green) {
        final text = significantText(green)?.toLowerCase();
        if (text == null ||
            (!text.startsWith('`') && aliasStopWords.contains(text))) {
          return failure<ParseError, SqlGreen>(
            CustomError('table alias', Location.zero),
          );
        }
        return succeed<ParseError, SqlGreen>(green);
      });

  /// `(name, name, ...)` used by table aliases and `USING`.
  late final SqlGreenParser columnList = sqlNode(SqlSyn.columnList, [
    singlePart(symbolToken('(')),
    singlePart(identifierToken()),
    manyParts(pairParts(symbolToken(','), identifierToken())),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  Parser<ParseError, List<SqlGreen>> _keywords(List<String> words) =>
      greenSeq([for (final word in words) singlePart(_keyword(word))]);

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

/// Wraps [green] in a located failure when [reason] is not null.
Parser<ParseError, SqlGreen> _validated(SqlGreen green, Reason reason) {
  if (reason == null) return succeed<ParseError, SqlGreen>(green);
  return failure<ParseError, SqlGreen>(
    CustomError(reason, Location.zero),
  ).expect(reason);
}

int _inlineRowWidth(GreenTree<SqlTok, SqlSyn> row) {
  var width = 0;
  for (final child in row.children) {
    if (child is GreenTree<SqlTok, SqlSyn> && child.kind != SqlSyn.token) {
      width++;
    }
  }
  return width;
}

int? _aliasWidth(GreenTree<SqlTok, SqlSyn> alias) {
  for (final child in alias.children) {
    if (child is GreenTree<SqlTok, SqlSyn> && child.kind == SqlSyn.columnList) {
      return _identifierCount(child);
    }
  }
  return null;
}

int _identifierCount(SqlGreen green) {
  var count = 0;
  void walk(SqlGreen node) {
    if (node is GreenToken<SqlTok, SqlSyn>) {
      if (node.kind == SqlTok.identifier) count++;
    } else if (node is GreenTree<SqlTok, SqlSyn>) {
      for (final child in node.children) {
        walk(child);
      }
    }
  }

  walk(green);
  return count;
}

bool _containsKeyword(SqlGreen green, String word) {
  if (isKeyword(green, word)) return true;
  if (green is GreenTree<SqlTok, SqlSyn>) {
    for (final child in green.children) {
      if (_containsKeyword(child, word)) return true;
    }
  }
  return false;
}
