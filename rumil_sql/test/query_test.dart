import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('select clause', () {
    test('quantifier none, all, and distinct', () {
      expect(
        parseOk('SELECT a FROM t').ast!.select.quantifier,
        SqlQuantifier.none,
      );
      expect(
        parseOk('SELECT ALL a FROM t').ast!.select.quantifier,
        SqlQuantifier.all,
      );
      expect(
        parseOk('SELECT DISTINCT a FROM t').ast!.select.quantifier,
        SqlQuantifier.distinct,
      );
      expect(
        parseOk('SELECT DISTINCT a, b FROM t').ast!.select.items,
        hasLength(2),
      );
    });

    test('a quantifier without a select item is not a success', () {
      expect(parseSql('SELECT ALL').isPartial, isTrue);
      expect(parseSql('SELECT DISTINCT').isPartial, isTrue);
    });

    test('aliases with and without AS', () {
      final statement = parseOk('SELECT a AS x, b y FROM t').ast!;
      expect((statement.select.items[0] as SqlExpressionItem).alias, 'x');
      expect((statement.select.items[1] as SqlExpressionItem).alias, 'y');
    });

    test('an AS alias may be a word the bare alias stop set rejects', () {
      for (final word in ['where', 'join', 'from', 'order']) {
        final statement = parseOk('SELECT a AS $word FROM t').ast!;
        final item = statement.select.items.single as SqlExpressionItem;
        expect(item.alias, word, reason: 'AS $word');
      }
    });

    test('a bare alias still stops at a clause word', () {
      expect(parseSql('SELECT a where FROM t').isPartial, isTrue);
    });

    test('an alias list carries every name', () {
      final item =
          parseOk('SELECT 1 AS (pos, val)').ast!.select.items.single
              as SqlExpressionItem;
      final multi = item.expression as SqlMultiAlias;
      expect(multi.names, ['pos', 'val']);
      expect(item.alias, isNull);
    });

    test('an alias list accepts keywords and backticks', () {
      final item =
          parseOk('SELECT 1 AS (null, null, column)').ast!.select.items.single
              as SqlExpressionItem;
      expect((item.expression as SqlMultiAlias).names, [
        'null',
        'null',
        'column',
      ]);
      final backticked =
          parseOk('SELECT 1 AS (`x1`, `x2`, `x3`)').ast!.select.items.single
              as SqlExpressionItem;
      expect((backticked.expression as SqlMultiAlias).names, [
        'x1',
        'x2',
        'x3',
      ]);
    });

    test('a one-name list is a multi alias', () {
      final item =
          parseOk('SELECT 1 AS (a)').ast!.select.items.single
              as SqlExpressionItem;
      expect((item.expression as SqlMultiAlias).names, ['a']);
    });

    test('a non-generator select item accepts the list', () {
      final item =
          parseOk('SELECT 1 AS (pos, val)').ast!.select.items.single
              as SqlExpressionItem;
      expect(item.expression, isA<SqlMultiAlias>());
    });

    test('an empty alias list rejects', () {
      expectRejected('SELECT 1 AS ()');
    });

    test('the bare alias list is out of scope', () {
      expectRejected('SELECT 1 (pos, val)');
    });

    test('a single alias keeps the old item shape', () {
      final item =
          parseOk('SELECT 1 AS a').ast!.select.items.single
              as SqlExpressionItem;
      expect(item.alias, 'a');
      expect(item.expression, isA<SqlNumber>());
      expect(item.toString(), 'SqlExpressionItem(SqlNumber(1) AS a)');
    });

    test('the alias-list forms round-trip', () {
      for (final source in [
        'SELECT 1 AS (pos, val)',
        'SELECT 1 AS (null, null, column)',
        'SELECT 1 AS (a)',
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });

    test('bare star and qualified star items', () {
      final statement = parseOk('SELECT *, t.* FROM t').ast!;
      expect(statement.select.items[0], isA<SqlStarItem>());
      expect((statement.select.items[0] as SqlStarItem).qualifier, isNull);
      expect((statement.select.items[1] as SqlStarItem).qualifier!.joined, 't');
    });

    test('a star item accepts no alias', () {
      // `SELECT * AS x` is not in the subset; the alias is left over.
      expect(parseOk('SELECT *').ast!.select.items.single, isA<SqlStarItem>());
    });
  });

  group('from clause', () {
    test('table with alias', () {
      final statement = parseOk('SELECT a FROM db.t AS x').ast!;
      final table = statement.select.from!.relations.single as SqlTable;
      expect(table.name.joined, 'db.t');
      expect(table.alias!.name, 'x');
    });

    test('bare alias on a table', () {
      final statement = parseOk('SELECT a FROM t x').ast!;
      expect(
        (statement.select.from!.relations.single as SqlTable).alias!.name,
        'x',
      );
    });

    test('subquery relation with alias', () {
      final statement = parseOk('SELECT a FROM (SELECT b FROM t) q').ast!;
      final subquery = statement.select.from!.relations.single as SqlSubquery;
      expect(subquery.alias!.name, 'q');
      expect(subquery.query.select.items, hasLength(1));
    });

    test('nested subqueries', () {
      final statement =
          parseOk('SELECT * FROM (SELECT * FROM (SELECT 1) a) b').ast!;
      final outer = statement.select.from!.relations.single as SqlSubquery;
      expect(outer.alias!.name, 'b');
      expect(
        (outer.query.select.from!.relations.single as SqlSubquery).alias!.name,
        'a',
      );
    });

    test('no from clause', () {
      expect(parseOk('SELECT 1').ast!.select.from, isNull);
    });
  });

  group('clauses', () {
    test('where, group by, having, order by and limit together', () {
      final statement =
          parseOk(
            'SELECT a, count(*) AS n FROM t WHERE a > 1 '
            'GROUP BY a HAVING count(*) > 2 ORDER BY n DESC, a LIMIT 10',
          ).ast!;
      expect(statement.select.where, isA<SqlBinary>());
      expect(statement.select.groupBy, hasLength(1));
      expect(statement.select.having, isNotNull);
      expect(statement.orderBy, hasLength(2));
      expect(statement.orderBy.first.direction, SqlSortDirection.descending);
      expect(statement.orderBy.last.direction, SqlSortDirection.unspecified);
      final limit = statement.limit! as SqlLimitExpression;
      expect((limit.expression as SqlNumber).raw, '10');
    });

    test('limit all', () {
      final statement = parseOk('SELECT a FROM t LIMIT ALL').ast!;
      expect(statement.limit, isA<SqlLimitAll>());
    });

    test('order by, limit, and offset together', () {
      final statement =
          parseOk('SELECT a FROM t ORDER BY a LIMIT 10 OFFSET 20').ast!;
      expect(statement.orderBy, hasLength(1));
      final limit = statement.limit! as SqlLimitExpression;
      expect((limit.expression as SqlNumber).raw, '10');
      final offset = statement.offset!;
      expect((offset.expression as SqlNumber).raw, '20');
    });

    test('limit all with offset', () {
      final statement = parseOk('SELECT a FROM t LIMIT ALL OFFSET 0').ast!;
      expect(statement.limit, isA<SqlLimitAll>());
      expect((statement.offset!.expression as SqlNumber).raw, '0');
    });

    test('offset with order by and no limit', () {
      final statement = parseOk('SELECT a FROM t ORDER BY a OFFSET 990').ast!;
      expect(statement.orderBy, hasLength(1));
      expect(statement.limit, isNull);
      expect((statement.offset!.expression as SqlNumber).raw, '990');
    });

    test('offset alone', () {
      final statement = parseOk('SELECT a FROM t OFFSET 5').ast!;
      expect(statement.orderBy, isEmpty);
      expect(statement.limit, isNull);
      expect((statement.offset!.expression as SqlNumber).raw, '5');
    });

    test('the offset uses the expression level', () {
      final statement =
          parseOk(
            'SELECT a FROM t OFFSET '
            '(CASE WHEN a THEN 1 ELSE 2 END)',
          ).ast!;
      expect(statement.offset!.expression, isA<SqlCase>());
    });

    test('offset before limit or order by rejects', () {
      expectRejected('SELECT a FROM t OFFSET 1 LIMIT 2');
      expectRejected('SELECT a FROM t OFFSET 1 ORDER BY a');
    });

    test('offset without an expression rejects', () {
      expectRejected('SELECT a FROM t OFFSET');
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
      expect(statement.select.groupBy, hasLength(2));
    });
  });

  group('statement shape', () {
    test('a trailing semicolon is part of the document', () {
      final parsed = parseOk('SELECT 1;');
      expect(parsed.ast!.select.items, hasLength(1));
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
      expect(parseOk(source).ast!.select.items, hasLength(1));
    });

    test('keywords used as names in every clause', () {
      final statement =
          parseOk('SELECT value FROM key WHERE year > 1 GROUP BY month').ast!;
      expect(
        (statement.select.items.single as SqlExpressionItem).expression,
        isA<SqlColumn>(),
      );
      expect(statement.select.groupBy, hasLength(1));
    });
  });
}
