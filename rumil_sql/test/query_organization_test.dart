import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('query-level clauses', () {
    test('SORT BY keeps keys, direction, and ordinal literals', () {
      final query = parseOk('select * from data sort by 1 desc').ast!;
      expect(query.orderBy, isEmpty);
      final key = query.sortBy.single;
      expect(key.expression, isA<SqlNumber>());
      expect(key.direction, SqlSortDirection.descending);
    });

    test('SORT BY zero stays an ordinal expression', () {
      final query = parseOk('select * from data sort by 0').ast!;
      expect((query.sortBy.single.expression as SqlNumber).raw, '0');
    });

    test('CLUSTER BY takes a comma-separated expression list', () {
      final query = parseOk('select * from t cluster by a, b').ast!;
      expect(query.clusterBy, hasLength(2));
      expect(query.distributeBy, isEmpty);
      expect(query.sortBy, isEmpty);
    });

    test('DISTRIBUTE BY takes a comma-separated expression list', () {
      final query = parseOk('select * from t distribute by a, b').ast!;
      expect(query.distributeBy, hasLength(2));
      expect(query.clusterBy, isEmpty);
      expect(query.sortBy, isEmpty);
    });

    test('DISTRIBUTE BY followed by SORT BY share one organization', () {
      final query =
          parseOk('select * from t distribute by a sort by b desc').ast!;
      expect(query.distributeBy, hasLength(1));
      expect(query.sortBy.single.direction, SqlSortDirection.descending);
    });

    test('the clauses combine with LIMIT and OFFSET at the query level', () {
      final query =
          parseOk(
            'select * from t distribute by a sort by b '
            'limit 5 offset 2',
          ).ast!;
      expect(query.distributeBy, hasLength(1));
      expect(query.sortBy, hasLength(1));
      expect(query.limit, isA<SqlLimitExpression>());
      expect(query.offset, isNotNull);
    });

    test('ORDER BY with CLUSTER, DISTRIBUTE, or SORT BY rejects', () {
      expectRejected('select * from t order by a cluster by b');
      expectRejected('select * from t order by a distribute by b');
      expectRejected('select * from t order by a sort by b');
    });

    test('CLUSTER BY with DISTRIBUTE or SORT BY rejects', () {
      expectRejected('select * from t cluster by a distribute by b');
      expectRejected('select * from t cluster by a sort by b');
    });
  });

  group('pipe clauses', () {
    test('distribute, cluster, and sort right sides', () {
      final distribute =
          parseOk('table t |> distribute by x').ast!.body as SqlPipe;
      expect(distribute.operator, isA<SqlPipeDistributeBy>());
      final cluster = parseOk('table t |> cluster by x').ast!.body as SqlPipe;
      expect(cluster.operator, isA<SqlPipeClusterBy>());
      final sort = parseOk('table t |> sort by x').ast!.body as SqlPipe;
      expect(sort.operator, isA<SqlPipeSortBy>());
    });

    test('SORT BY then DISTRIBUTE BY splits across the pipe and query', () {
      final query = parseOk('table t |> sort by x distribute by x').ast!;
      final pipe = query.body as SqlPipe;
      expect(pipe.operator, isA<SqlPipeSortBy>());
      expect(query.distributeBy, hasLength(1));
    });

    test('DISTRIBUTE BY then SORT BY stays one pipe organization', () {
      final body =
          parseOk('table t |> distribute by y sort by x').ast!.body as SqlPipe;
      final operator = body.operator as SqlPipeSortBy;
      expect(operator.distributeBy, hasLength(1));
      expect(operator.sortBy, hasLength(1));
    });

    test('a pipe group cannot combine with LIMIT or OFFSET', () {
      expectRejected('table t |> distribute by x limit 1');
      expectRejected('table t |> cluster by x offset 1');
      expectRejected('table t |> sort by x limit 1');
    });

    test('ORDER BY and SORT BY are rejected together', () {
      expectRejected('table t |> order by x sort by x');
    });

    test('the existing order and limit pipe forms are unchanged', () {
      final order = parseOk('table t |> order by x').ast!.body as SqlPipe;
      expect(order.operator, isA<SqlPipeOrderBy>());
      final limit = parseOk('table t |> limit 1 offset 2').ast!.body as SqlPipe;
      expect(limit.operator, isA<SqlPipeLimit>());
    });
  });

  group('the six corpus statements', () {
    const statements = <String>[
      'select * from data sort by 1 desc',
      'select * from data sort by 0',
      'table t |> distribute by x',
      'table t |> cluster by x',
      'table t |> sort by x distribute by x',
      'table t |> select 1 + 2 as result |> distribute by x',
    ];
    for (final sql in statements) {
      test(sql, () {
        parseOk(sql);
      });
    }
  });

  test('transform.sql 49 parses with its inner CLUSTER BY', () {
    final body =
        parseOk(
              'FROM ('
              'SELECT TRANSFORM(a, b) USING \'cat\' AS (a, b) '
              'FROM complex_trans CLUSTER BY a'
              ') map_output '
              "SELECT TRANSFORM(a, b) USING 'cat' AS (a, b)",
            ).ast!.body
            as SqlFromStatement;
    final inner = body.from.relations.single as SqlSubquery;
    expect(inner.query.body, isA<SqlTransform>());
    expect(inner.query.clusterBy, hasLength(1));
  });

  group('queries without the clauses are unchanged', () {
    test('a plain SELECT has empty clause lists', () {
      final query = parseOk('select a from t').ast!;
      expect(query.orderBy, isEmpty);
      expect(query.clusterBy, isEmpty);
      expect(query.distributeBy, isEmpty);
      expect(query.sortBy, isEmpty);
    });

    test('ORDER BY and LIMIT keep their existing AST', () {
      final query = parseOk('select a from t order by a limit 1').ast!;
      expect(query.orderBy, hasLength(1));
      expect(query.limit, isA<SqlLimitExpression>());
      expect(query.clusterBy, isEmpty);
      expect(query.distributeBy, isEmpty);
      expect(query.sortBy, isEmpty);
    });

    test('the existing toString for a plain query is unchanged', () {
      expect(
        parseOk('select 1').ast.toString(),
        'SqlQuery(body: SqlSelect(quantifier: SqlQuantifier.none, '
        'items: [SqlExpressionItem(SqlNumber(1))], from: null, where: null, '
        'groupBy: [], having: null, windows: []), orderBy: [], '
        'limit: null, offset: null)',
      );
    });
  });
}
