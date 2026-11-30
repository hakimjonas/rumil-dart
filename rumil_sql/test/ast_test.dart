import 'package:test/test.dart';

import 'helpers.dart';

/// Whole-tree shape for one statement, via the AST's debug rendering.
String shape(String source) => parseOk(source).ast.toString();

void main() {
  test('literal projection', () {
    expect(
      shape('SELECT 1'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: [SqlExpressionItem(SqlNumber(1))], '
      'from: null, where: null, groupBy: [], having: null, orderBy: [], '
      'limit: null)',
    );
  });

  test('projection with aliases and a table', () {
    expect(
      shape('SELECT a AS x, b y FROM db.t'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: '
      '[SqlExpressionItem(SqlColumn(a) AS x), SqlExpressionItem(SqlColumn(b) AS y)], '
      'from: SqlFrom([SqlTable(db.t)]), where: null, groupBy: [], having: null, '
      'orderBy: [], limit: null)',
    );
  });

  test('aggregate with a star argument', () {
    expect(
      shape('SELECT count(*) AS n FROM t'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: '
      '[SqlExpressionItem(SqlFunctionCall(count, []) AS n)], '
      'from: SqlFrom([SqlTable(t)]), where: null, groupBy: [], having: null, '
      'orderBy: [], limit: null)',
    );
  });

  test('where, group by, having', () {
    expect(
      shape('SELECT a, sum(b) FROM t WHERE a > 1 GROUP BY a HAVING sum(b) > 2'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: '
      '[SqlExpressionItem(SqlColumn(a)), '
      'SqlExpressionItem(SqlFunctionCall(sum, [SqlColumn(b)]))], '
      'from: SqlFrom([SqlTable(t)]), where: SqlBinary(SqlColumn(a) > SqlNumber(1)), '
      'groupBy: [SqlColumn(a)], '
      'having: SqlBinary(SqlFunctionCall(sum, [SqlColumn(b)]) > SqlNumber(2)), '
      'orderBy: [], limit: null)',
    );
  });

  test('order by and limit', () {
    expect(
      shape('SELECT a FROM t ORDER BY a DESC, b LIMIT 5'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: [SqlExpressionItem(SqlColumn(a))], '
      'from: SqlFrom([SqlTable(t)]), where: null, groupBy: [], having: null, '
      'orderBy: [SqlSortKey(SqlColumn(a), SqlSortDirection.descending), '
      'SqlSortKey(SqlColumn(b), SqlSortDirection.unspecified)], '
      'limit: SqlLimitExpression(SqlNumber(5)))',
    );
  });

  test('search case with a negative test', () {
    expect(
      shape("SELECT CASE WHEN a IS NOT NULL THEN 'y' END AS f FROM t"),
      'SqlSelect(quantifier: SqlQuantifier.none, items: '
      '[SqlExpressionItem(SqlCase([SqlWhen(SqlIsNull(SqlColumn(a), negated: '
      'true) -> SqlString(y))], else: null) AS f)], '
      'from: SqlFrom([SqlTable(t)]), where: null, groupBy: [], having: null, '
      'orderBy: [], limit: null)',
    );
  });

  test('cast with a parameterized type', () {
    expect(
      shape('SELECT CAST(a AS DECIMAL(10, 2)) FROM t'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: '
      '[SqlExpressionItem(SqlCast(SqlColumn(a) AS SqlType(DECIMAL(10, 2))))], '
      'from: SqlFrom([SqlTable(t)]), where: null, groupBy: [], having: null, '
      'orderBy: [], limit: null)',
    );
  });

  test('window function with partition and order', () {
    expect(
      shape('SELECT sum(x) OVER (PARTITION BY a ORDER BY b) FROM t'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: '
      '[SqlExpressionItem(SqlFunctionCall(sum, [SqlColumn(x)]) OVER '
      'SqlWindow([SqlColumn(a)], [SqlSortKey(SqlColumn(b), '
      'SqlSortDirection.unspecified)]))], '
      'from: SqlFrom([SqlTable(t)]), where: null, groupBy: [], having: null, '
      'orderBy: [], limit: null)',
    );
  });

  test('subquery relation', () {
    expect(
      shape('SELECT a FROM (SELECT b FROM t) q WHERE a IN (1, 2)'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: [SqlExpressionItem(SqlColumn(a))], '
      'from: SqlFrom([SqlSubquery(SqlSelect(quantifier: SqlQuantifier.none, items: '
      '[SqlExpressionItem(SqlColumn(b))], from: SqlFrom([SqlTable(t)]), where: null, '
      'groupBy: [], having: null, orderBy: [], limit: null) AS q)]), '
      'where: SqlIn(SqlColumn(a), [SqlNumber(1), SqlNumber(2)], negated: false), '
      'groupBy: [], having: null, orderBy: [], limit: null)',
    );
  });

  test('between, with conjunction outside the predicate', () {
    expect(
      shape('SELECT a BETWEEN 1 AND 2 AND b FROM t'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: '
      '[SqlExpressionItem(SqlBinary(SqlBetween(SqlColumn(a), SqlNumber(1), '
      'SqlNumber(2), negated: false) AND SqlColumn(b)))], '
      'from: SqlFrom([SqlTable(t)]), where: null, groupBy: [], having: null, '
      'orderBy: [], limit: null)',
    );
  });

  test('qualified star', () {
    expect(
      shape('SELECT t.* FROM t'),
      'SqlSelect(quantifier: SqlQuantifier.none, items: [SqlStarItem(t)], from: SqlFrom([SqlTable(t)]), '
      'where: null, groupBy: [], having: null, orderBy: [], limit: null)',
    );
  });

  test('distinct flag', () {
    expect(
      shape('SELECT DISTINCT a FROM t'),
      'SqlSelect(quantifier: SqlQuantifier.distinct, items: [SqlExpressionItem(SqlColumn(a))], '
      'from: SqlFrom([SqlTable(t)]), where: null, groupBy: [], having: null, '
      'orderBy: [], limit: null)',
    );
  });
}
