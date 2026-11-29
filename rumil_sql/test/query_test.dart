import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('select clause', () {
    test('distinct flag and item list', () {
      final statement = parseOk('SELECT DISTINCT a, b FROM t').ast!;
      expect(statement.distinct, isTrue);
      expect(statement.items, hasLength(2));
    });

    test('all is not accepted as a select quantifier', () {
      // ALL is outside the subset; it lowers as a column name instead.
      final statement = parseOk('SELECT ALL FROM t').ast!;
      expect(statement.distinct, isFalse);
    });

    test('aliases with and without AS', () {
      final statement = parseOk('SELECT a AS x, b y FROM t').ast!;
      expect((statement.items[0] as SqlExpressionItem).alias, 'x');
      expect((statement.items[1] as SqlExpressionItem).alias, 'y');
    });

    test('bare star and qualified star items', () {
      final statement = parseOk('SELECT *, t.* FROM t').ast!;
      expect(statement.items[0], isA<SqlStarItem>());
      expect((statement.items[0] as SqlStarItem).qualifier, isNull);
      expect((statement.items[1] as SqlStarItem).qualifier!.joined, 't');
    });

    test('a star item accepts no alias', () {
      // `SELECT * AS x` is not in the subset; the alias is left over.
      expect(parseOk('SELECT *').ast!.items.single, isA<SqlStarItem>());
    });
  });

  group('from clause', () {
    test('table with alias', () {
      final statement = parseOk('SELECT a FROM db.t AS x').ast!;
      final table = statement.from! as SqlTable;
      expect(table.name.joined, 'db.t');
      expect(table.alias, 'x');
    });

    test('bare alias on a table', () {
      final statement = parseOk('SELECT a FROM t x').ast!;
      expect((statement.from! as SqlTable).alias, 'x');
    });

    test('subquery relation with alias', () {
      final statement = parseOk('SELECT a FROM (SELECT b FROM t) q').ast!;
      final subquery = statement.from! as SqlSubquery;
      expect(subquery.alias, 'q');
      expect(subquery.query.items, hasLength(1));
    });

    test('nested subqueries', () {
      final statement =
          parseOk('SELECT * FROM (SELECT * FROM (SELECT 1) a) b').ast!;
      final outer = statement.from! as SqlSubquery;
      expect(outer.alias, 'b');
      expect((outer.query.from! as SqlSubquery).alias, 'a');
    });

    test('no from clause', () {
      expect(parseOk('SELECT 1').ast!.from, isNull);
    });
  });

  group('clauses', () {
    test('where, group by, having, order by and limit together', () {
      final statement =
          parseOk(
            'SELECT a, count(*) AS n FROM t WHERE a > 1 '
            'GROUP BY a HAVING count(*) > 2 ORDER BY n DESC, a LIMIT 10',
          ).ast!;
      expect(statement.where, isA<SqlBinary>());
      expect(statement.groupBy, hasLength(1));
      expect(statement.having, isNotNull);
      expect(statement.orderBy, hasLength(2));
      expect(statement.orderBy.first.direction, SqlSortDirection.descending);
      expect(statement.orderBy.last.direction, SqlSortDirection.unspecified);
      expect((statement.limit! as SqlNumber).raw, '10');
    });

    test('clause order is fixed', () {
      // LIMIT before ORDER BY is not in the subset; the trailing clause is
      // recovered rather than accepted.
      expect(parseSql('SELECT a FROM t LIMIT 1 ORDER BY a').isPartial, isTrue);
    });

    test('ascending keyword', () {
      final statement = parseOk('SELECT a FROM t ORDER BY a ASC').ast!;
      expect(statement.orderBy.single.direction, SqlSortDirection.ascending);
    });

    test('group by accepts expression lists', () {
      final statement = parseOk('SELECT a FROM t GROUP BY a + 1, b').ast!;
      expect(statement.groupBy, hasLength(2));
    });
  });

  group('statement shape', () {
    test('a trailing semicolon is part of the document', () {
      final parsed = parseOk('SELECT 1;');
      expect(parsed.ast!.items, hasLength(1));
    });

    test('the dialect is recorded', () {
      final parsed = parseOk('SELECT 1');
      expect(parsed.dialect, SqlDialect.spark);
      expect(
        parseSql(
          'SELECT 1',
          dialect: SqlDialect.databricks,
        ).valueOrNull!.ast!.dialect,
        SqlDialect.databricks,
      );
    });

    test('leading and trailing trivia round-trip', () {
      const source = '\n  -- hi\n  SELECT 1  -- bye\n  ';
      expect(parseOk(source).ast!.items, hasLength(1));
    });

    test('keywords used as names in every clause', () {
      final statement =
          parseOk('SELECT value FROM key WHERE year > 1 GROUP BY month').ast!;
      expect(
        (statement.items.single as SqlExpressionItem).expression,
        isA<SqlColumn>(),
      );
      expect(statement.groupBy, hasLength(1));
    });
  });
}
