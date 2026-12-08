import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('identifier-lite function names', () {
    test('a string literal name resolves and keeps the arguments', () {
      final item =
          selectOf(
                parseOk(
                  "SELECT IDENTIFIER('abs')(c1) FROM VALUES(-1) AS T(c1)",
                ),
              ).items.single
              as SqlExpressionItem;
      final call = item.expression as SqlFunctionCall;
      expect(call.name.joined, 'abs');
      expect(call.arguments, hasLength(1));
    });

    test('a backticked identifier is accepted', () {
      final item =
          selectOf(
                parseOk(
                  "SELECT `IDENTIFIER`('abs')(c1) FROM VALUES(-1) AS T(c1)",
                ),
              ).items.single
              as SqlExpressionItem;
      expect((item.expression as SqlFunctionCall).name.joined, 'abs');
    });

    test('a non-literal name keeps the source text', () {
      final query = parseOk('VALUES(IDENTIFIER(1)())').ast!;
      final table = query.body as SqlInlineTableQuery;
      final call = table.rows.single.single as SqlFunctionCall;
      expect(call.name.joined, '1');
      expect(call.arguments, isEmpty);
    });

    test('a multi-part string name stays multi-part', () {
      final query = parseOk("VALUES(IDENTIFIER('a.b.c.d')())").ast!;
      final table = query.body as SqlInlineTableQuery;
      final call = table.rows.single.single as SqlFunctionCall;
      expect(call.name.parts, ['a', 'b', 'c', 'd']);
    });
  });

  group('identifier-lite table and column names', () {
    test('the alias and every column name accept IDENTIFIER', () {
      final select = selectOf(
        parseOk(
          'SELECT my_table.* FROM VALUES (1, 2) '
          "AS IDENTIFIER('my_table')(IDENTIFIER('c1'), IDENTIFIER('c2'))",
        ),
      );
      final table = select.from!.relations.single as SqlInlineTable;
      expect(table.alias?.name, 'my_table');
      expect(table.alias?.columns, ['c1', 'c2']);
      expect(table.rows.single, hasLength(2));
    });

    test('a USING column list accepts IDENTIFIER', () {
      final select = selectOf(
        parseOk(
          'SELECT T1.c1 FROM VALUES(1) AS T1(c1) '
          'JOIN VALUES(1) AS T2(c1) USING (IDENTIFIER(\'c1\'))',
        ),
      );
      final join = select.from!.relations.single as SqlJoin;
      expect(join.criteria?.using, ['c1']);
    });
  });

  group('aliased row expressions', () {
    test('aliases are accepted and dropped from the row values', () {
      final select = selectOf(
        parseOk('select * from values ("one", 1 as one) as data(a, b)'),
      );
      final table = select.from!.relations.single as SqlInlineTable;
      expect(table.alias?.columns, ['a', 'b']);
      expect(table.rows.single, hasLength(2));
      expect(table.rows.single.first, isA<SqlString>());
    });

    test('multiple aliased rows and a non-foldable expression', () {
      final select = selectOf(
        parseOk(
          'select a from (values '
          '(1 as id, current_timestamp() as ts), '
          '(2 as id, current_timestamp() as ts)) as t(a, b)',
        ),
      );
      final subquery = select.from!.relations.single as SqlSubquery;
      final table = subquery.query.body as SqlInlineTableQuery;
      expect(table.rows, hasLength(2));
      expect(table.rows.first, hasLength(2));
      expect(table.rows.first.last, isA<SqlFunctionCall>());
    });

    test('a row without a table alias keeps the aliased expressions', () {
      final select = selectOf(parseOk('select * from values (1 as a, 2 as b)'));
      final table = select.from!.relations.single as SqlInlineTable;
      expect(table.alias, isNull);
      expect(table.rows.single, hasLength(2));
    });
  });

  group('the ten accepted statements', () {
    const statements = <String>[
      "SELECT IDENTIFIER('abs')(c1) FROM VALUES(-1) AS T(c1)",
      "SELECT `IDENTIFIER`('abs')(c1) FROM VALUES(-1) AS T(c1)",
      'VALUES(IDENTIFIER(1)())',
      "VALUES(IDENTIFIER('a.b.c.d')())",
      'SELECT T1.c1 FROM VALUES(1) AS T1(c1) '
          "JOIN VALUES(1) AS T2(c1) USING (IDENTIFIER('c1'))",
      'SELECT my_table.* FROM VALUES (1, 2) AS '
          "IDENTIFIER('my_table')(IDENTIFIER('c1'), IDENTIFIER('c2'))",
      'select * from values ("one", 1 as one) as data(a, b)',
      'select a from (values (1 as id, current_timestamp() as ts), '
          '(2 as id, current_timestamp() as ts)) as t(a, b)',
      "select * from values (1 as id, 'a' as name), "
          "(2 as id, 'b' as name) as t(a, b)",
      'select * from values (1 as a, 2 as b)',
    ];
    for (final sql in statements) {
      test(sql, () {
        parseOk(sql);
      });
    }
  });

  group('rejections', () {
    test('a malformed or multi-part identifier-lite name', () {
      expectRejected("SELECT IDENTIFIER('c 1') FROM VALUES(1) AS T(`c 1`)");
      expectRejected("SELECT IDENTIFIER('') FROM VALUES(1) AS T(``)");
      expectRejected(
        "SELECT row_number() OVER IDENTIFIER('x.win') "
        'FROM VALUES(1) AS T(c1) WINDOW win AS (ORDER BY c1)',
      );
      expectRejected(
        "SELECT * FROM VALUES (1, 2) AS IDENTIFIER('schema.table')(c1, c2)",
      );
    });

    test('the inline-table arity validation stays', () {
      expectRejected(
        'select * from values ("one", 2.0), ("two") as data(a, b)',
      );
      expectRejected('select * from values ("one"), ("two") as data(a, b)');
      expectRejected('select * from values (1, 2) as t(a)');
      expectRejected(
        'select udf(a), udf(b) from values ("one", 2.0), ("two") as data(a, b)',
      );
    });

    test('the narrow eager cast evaluation stays', () {
      expectRejected(
        'SELECT a, b FROM (VALUES(1,1),(2,2),(3,(cast(\'nan\' as int)))) t(a,b)',
      );
      expect(parseOk("select * from values (cast('3' as int))"), isNotNull);
    });
  });

  group('plain inline tables are unchanged', () {
    test('VALUES (1, 2) keeps its row shape', () {
      final query = parseOk('select * from values (1, 2)').ast!;
      final table =
          (query.body as SqlSelect).from!.relations.single as SqlInlineTable;
      expect(table.alias, isNull);
      expect(table.rows.single, hasLength(2));
      expect(table.rows.single.first, isA<SqlNumber>());
    });
  });
}
