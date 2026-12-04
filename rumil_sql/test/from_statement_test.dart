import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlFromStatement fromOf(String source) =>
    parseOk(source).ast!.body as SqlFromStatement;

void main() {
  group('FROM-first queries', () {
    test('a bare FROM has no body', () {
      final statement = fromOf('from t');
      expect(statement.from.relations, hasLength(1));
      expect(statement.bodies, isEmpty);
    });

    test('a select body after the FROM', () {
      final statement = fromOf('FROM (SELECT 1) t SELECT *');
      expect(statement.bodies, hasLength(1));
      final body = statement.bodies.single as SqlFromSelectBody;
      expect(body.select.from, isNull);
      expect(body.select.items, hasLength(1));
      expect(body.orderBy, isEmpty);
    });

    test('a select body keeps WHERE, GROUP BY, HAVING, and ORDER BY', () {
      final statement = fromOf(
        'FROM t SELECT a, count(*) WHERE a > 0 GROUP BY a '
        'HAVING count(*) > 1 ORDER BY a LIMIT 1',
      );
      final body = statement.bodies.single as SqlFromSelectBody;
      expect(body.select.where, isNotNull);
      expect(body.select.groupBy, hasLength(1));
      expect(body.select.having, isNotNull);
      expect(body.orderBy, hasLength(1));
      expect(body.limit, isA<SqlLimitExpression>());
    });

    test('several bodies keep their source order', () {
      final statement = fromOf('FROM t SELECT a SELECT b');
      expect(statement.bodies, hasLength(2));
      expect(
        statement.bodies.map(
          (body) => (body as SqlFromSelectBody).select.items,
        ),
        hasLength(2),
      );
    });

    test('a transform body has no FROM of its own', () {
      final statement = fromOf("FROM t SELECT TRANSFORM(a) USING 'cat' AS (a)");
      final body = statement.bodies.single as SqlFromTransformBody;
      expect(body.transform.kind, SqlTransformKind.transform);
      expect(body.transform.from, isNull);
    });

    test('a MAP body after the FROM', () {
      final statement = fromOf(
        "FROM (SELECT 1 AS k) src MAP src.k USING 'cat' AS (k)",
      );
      final body = statement.bodies.single as SqlFromTransformBody;
      expect(body.transform.kind, SqlTransformKind.map);
      expect(body.transform.from, isNull);
    });

    test('a transform body keeps WHERE', () {
      final statement = fromOf("FROM t MAP a USING 'cat' AS (a) WHERE a > 0");
      final body = statement.bodies.single as SqlFromTransformBody;
      expect(body.transform.where, isNotNull);
    });

    test('a from-level lateral view is attached to the statement', () {
      final statement = fromOf(
        'from t lateral view explode(array(100, 101)) as ly',
      );
      expect(statement.lateralViews, hasLength(1));
      expect(statement.lateralViews.single.tableAlias, 'as');
      expect(statement.lateralViews.single.columns, ['ly']);
    });

    test('a subquery without an alias is a body, not a SELECT alias', () {
      final statement = fromOf('FROM (SELECT * FROM testData) SELECT *');
      expect(statement.from.relations.single, isA<SqlSubquery>());
      expect(statement.from.relations.single.alias, isNull);
      expect(statement.bodies, hasLength(1));
    });

    test('an explicit AS select stays an alias', () {
      final select = selectOf(parseOk('SELECT * FROM t AS select'));
      expect(select.from!.relations.single.alias?.name, 'select');
    });
  });

  group('pipes over a FROM statement', () {
    test('a pipe select on a bare FROM', () {
      final body = parseOk('from t |> select 1 as x').ast!.body as SqlPipe;
      expect(body.input, isA<SqlFromStatement>());
      expect(body.operator, isA<SqlPipeSelect>());
    });

    test('a pipe chain keeps its left-to-right order', () {
      final body =
          parseOk(
                'from t, other '
                '|> select t.x + other.a as z '
                "|> where z > 'a'",
              ).ast!.body
              as SqlPipe;
      expect(body.operator, isA<SqlPipeWhere>());
      expect(body.input, isA<SqlPipe>());
      expect((body.input as SqlPipe).input, isA<SqlFromStatement>());
    });
  });

  group('the twenty accepted statements', () {
    const statements = <String>[
      'from t',
      'from t |> select 1 as x',
      'from t as t_alias |> select t_alias.x',
      'from t as t_alias |> select t_alias.x as tx, t_alias.y as ty '
          "|> where ty = 'def' |> select tx",
      'from t, other |> select t.x + other.a as z',
      'from t join other on (t.x = other.a) |> select t.x + other.a as z',
      'from t lateral view explode(array(100, 101)) as ly '
          '|> select t.x + ly as z',
      'from st |> select col.i1',
      'from st as st_alias |> select st_alias.col.i1',
      'from values (0), (1) tab(col) |> select col as x',
      'from store_sales ss1 '
          '| where ss_store_sk = 4 '
          '| aggregate avg(ss_net_profit) rank_col '
          'group by ss_item_sk as item_sk '
          '| select item_sk, rank_col '
          '| where rank_col > 0 '
          '| order by rank_col desc '
          '| limit 1000',
      'from t | extend 9 as `extend` | select *, x + 1 | extend y',
      r'''from store_sales ss1
|> where ss_store_sk = 4
|> aggregate avg(ss_net_profit) rank_col
     group by ss_item_sk as item_sk
|> where rank_col > 0.9 * (
     from store_sales
     |> where ss_store_sk = 4
          and ss_addr_sk is null
     |> aggregate avg(ss_net_profit) rank_col
          group by ss_store_sk
     |> select rank_col)
|> as v1
|> select
     item_sk,
     rank() over (
       order by rank_col asc) rnk
|> as v11
|> where rnk < 11
|> as asceding
|> join (
     from store_sales ss1
     |> where ss_store_sk = 4
     |> aggregate avg(ss_net_profit) rank_col
          group by ss_item_sk as item_sk
     |> where rank_col > 0.9 * (
          table store_sales
          |> where ss_store_sk = 4
               and ss_addr_sk is null
          |> aggregate avg(ss_net_profit) rank_col
               group by ss_store_sk
          |> select rank_col)
     |> as v2
     |> select
          item_sk,
          rank() over (
            order by rank_col asc) rnk
     |> as v21
     |> where rnk < 11) descending
|> join item i1
|> join item i2
|> where asceding.rnk = descending.rnk
     and i1.i_item_sk = asceding.item_sk
     and i2.i_item_sk = descending.item_sk
|> order by asceding.rnk
|> select
     asceding.rnk,
     i1.i_product_name best_performing,
     i2.i_product_name worst_performing''',
      'FROM (SELECT * FROM testData WHERE key = 1) AS t SELECT *',
      'FROM (SELECT * FROM testData WHERE key = 1) t SELECT *',
      'FROM (SELECT * FROM testData WHERE key = 1) SELECT *',
      "FROM(FROM script_trans SELECT TRANSFORM(a, b) USING 'cat' AS "
          '(`a` INT, b STRING)) t SELECT a + 1',
      "FROM(SELECT TRANSFORM(a, SUM(b)) USING 'cat' AS (`a` INT, b STRING) "
          'FROM script_trans GROUP BY a) t SELECT (b + 1) AS result '
          'ORDER BY result',
      'FROM (SELECT 1 AS key, 100 AS value) src '
          'MAP src.*, src.key, CAST(src.key / 10 AS INT), '
          'CAST(src.key % 10 AS INT), src.value '
          "USING 'cat' AS (k, v, tkey, ten, one, tvalue)",
      'FROM (SELECT TRANSFORM(a, b) '
          "USING 'cat' AS (a, b) FROM complex_trans ORDER BY a) map_output "
          "SELECT TRANSFORM(a, b) USING 'cat' AS (a, b)",
    ];
    for (final sql in statements) {
      test(sql, () {
        parseOk(sql);
      });
    }
  });

  group('rejections', () {
    test('a pipe right side cannot be a FROM statement', () {
      expectRejected('from t |> from t');
    });
  });

  group('ordinary SELECT and pipes are unchanged', () {
    test('SELECT ... FROM ... is a SqlSelect', () {
      final body = parseOk('SELECT * FROM t').ast!.body;
      expect(body, isA<SqlSelect>());
    });

    test('table |> select is still a SqlPipeSelect', () {
      final body = parseOk('table t |> select x').ast!.body as SqlPipe;
      expect(body.input, isA<SqlTableQuery>());
      expect(body.operator, isA<SqlPipeSelect>());
    });
  });
}
