import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlLateralView onlyLateralView(String source) =>
    selectOf(parseOk(source)).lateralViews.single;

void main() {
  group('lateral view', () {
    test('a generator, table alias, and column alias', () {
      final view = onlyLateralView(
        'SELECT * FROM t LATERAL VIEW explode(arr) t2 AS item',
      );
      expect(view.outer, isFalse);
      expect(view.generator, isA<SqlFunctionCall>());
      expect((view.generator as SqlFunctionCall).name.joined, 'explode');
      expect((view.generator as SqlFunctionCall).arguments, hasLength(1));
      expect(view.tableAlias, 't2');
      expect(view.columns, ['item']);
    });

    test('OUTER is carried', () {
      final view = onlyLateralView(
        'SELECT * FROM t LATERAL VIEW OUTER explode(arr) t2 AS item',
      );
      expect(view.outer, isTrue);
    });

    test('multiple column aliases keep their order', () {
      final view = onlyLateralView(
        'SELECT * FROM t LATERAL VIEW explode(arr) t2 AS a, b, c',
      );
      expect(view.columns, ['a', 'b', 'c']);
    });

    test('the column aliases are optional', () {
      final view = onlyLateralView(
        'SELECT * FROM t LATERAL VIEW explode(arr) t2',
      );
      expect(view.columns, isEmpty);
    });

    test('an empty argument list parses', () {
      final view = onlyLateralView('SELECT * FROM t LATERAL VIEW noop() t2');
      expect((view.generator as SqlFunctionCall).arguments, isEmpty);
    });

    test('several lateral views keep their source order', () {
      final select = selectOf(
        parseOk(
          'SELECT * FROM t LATERAL VIEW explode(a) x AS c1 '
          'LATERAL VIEW OUTER explode(c1) y AS c2',
        ),
      );
      expect(select.lateralViews.map((view) => view.tableAlias), ['x', 'y']);
      expect(select.lateralViews.map((view) => view.outer), [false, true]);
    });

    test('IDENTIFIER resolves the table and column names', () {
      final view = onlyLateralView(
        'SELECT * FROM t LATERAL VIEW explode(arr) '
        "IDENTIFIER('tbl') AS IDENTIFIER('col')",
      );
      expect(view.tableAlias, 'tbl');
      expect(view.columns, ['col']);
    });

    test('the clause is left of WHERE, GROUP BY, HAVING, and WINDOW', () {
      final select = selectOf(
        parseOk(
          'SELECT * FROM t LATERAL VIEW explode(arr) x AS item '
          'WHERE item > 0 GROUP BY item HAVING count(*) > 0 '
          'WINDOW w AS (PARTITION BY item)',
        ),
      );
      expect(select.lateralViews, hasLength(1));
      expect(select.where, isNotNull);
      expect(select.groupBy, hasLength(1));
      expect(select.having, isNotNull);
      expect(select.windows, hasLength(1));
    });
  });

  group('the six corpus statements', () {
    test('identifier-clause 215', () {
      final select = selectOf(
        parseOk(
          'SELECT * FROM lateral_test LATERAL VIEW explode(arr) '
          "IDENTIFIER('tbl') AS IDENTIFIER('col') ORDER BY ALL",
        ),
      );
      expect(select.lateralViews.single.tableAlias, 'tbl');
      expect(select.lateralViews.single.columns, ['col']);
    });

    test('identifier-clause 216', () {
      final select = selectOf(
        parseOk(
          'SELECT * FROM lateral_test LATERAL VIEW OUTER explode(arr) '
          "IDENTIFIER('my_table') AS IDENTIFIER('my_col') ORDER BY ALL",
        ),
      );
      expect(select.lateralViews.single.outer, isTrue);
      expect(select.lateralViews.single.tableAlias, 'my_table');
      expect(select.lateralViews.single.columns, ['my_col']);
    });

    test('postgreSQL/aggregates_part2 27', () {
      final select = selectOf(
        parseOk(
          'select t1.max_unique2, g from '
          '(select max(unique2) as max_unique2 FROM tenk1) t1 '
          'LATERAL VIEW explode(array(1,2,3)) t2 AS g',
        ),
      );
      expect(select.lateralViews.single.tableAlias, 't2');
      expect(
        (select.lateralViews.single.generator as SqlFunctionCall).name.joined,
        'explode',
      );
    });

    test('sql-udf 293 keeps the AS-as-table-name parse', () {
      final select = selectOf(
        parseOk(
          'SELECT * FROM ta LATERAL VIEW '
          'EXPLODE(ARRAY(foo3_1b(x[0]), foo3_1b(x[1]))) AS t',
        ),
      );
      expect(select.lateralViews.single.tableAlias, 'AS');
      expect(select.lateralViews.single.columns, ['t']);
    });

    test('udf/postgreSQL/udf-aggregates_part2 23', () {
      final select = selectOf(
        parseOk(
          'select t1.max_unique2, udf(g) from '
          '(select max(udf(unique2)) as max_unique2 FROM tenk1) t1 '
          'LATERAL VIEW explode(array(1,2,3)) t2 AS g',
        ),
      );
      expect(select.lateralViews.single.tableAlias, 't2');
    });

    test('transform.sql 34 parses with two lateral views', () {
      final transform =
          parseOk(
                'SELECT TRANSFORM(b, MAX(a), CAST(SUM(c) AS STRING), '
                'myCol, myCol2) '
                "USING 'cat' AS (a STRING, b STRING, c STRING, "
                'd ARRAY<INT>, e STRING) '
                'FROM script_trans '
                'LATERAL VIEW explode(array(array(1,2,3))) myTable AS myCol '
                'LATERAL VIEW explode(myTable.myCol) myTable2 AS myCol2 '
                'WHERE a <= 4 GROUP BY b, myCol, myCol2 HAVING max(a) > 1',
              ).ast!.body
              as SqlTransform;
      expect(transform.lateralViews, hasLength(2));
      expect(transform.lateralViews.map((view) => view.tableAlias), [
        'myTable',
        'myTable2',
      ]);
      expect(transform.lateralViews.last.columns, ['myCol2']);
    });
  });

  group('rejections', () {
    test('a missing table alias', () {
      expectRejected('SELECT * FROM t LATERAL VIEW explode(arr)');
    });

    test('a missing generator parenthesis', () {
      expectRejected('SELECT * FROM t LATERAL VIEW explode arr t2');
    });

    test('AS with no column alias', () {
      expectRejected('SELECT * FROM t LATERAL VIEW explode(arr) t2 AS');
    });

    test('a generator that is not a call', () {
      expectRejected('SELECT * FROM t LATERAL VIEW (arr) t2');
    });
  });

  group('lateral joins are unchanged', () {
    test('CROSS JOIN LATERAL is a join, not a lateral view', () {
      final select = selectOf(
        parseOk('SELECT * FROM t1 CROSS JOIN LATERAL (SELECT 1) x'),
      );
      expect(select.lateralViews, isEmpty);
      final join = (select.from!.relations.single as SqlJoin);
      expect(join.lateral, isTrue);
      expect(join.right, isA<SqlSubquery>());
    });

    test('a comma list keeps its LATERAL relation', () {
      final select = selectOf(
        parseOk('SELECT * FROM t1, LATERAL (SELECT t1.c1) x'),
      );
      expect(select.lateralViews, isEmpty);
      final relations = select.from!.relations;
      expect(relations.last, isA<SqlLateralRelation>());
    });
  });
}
