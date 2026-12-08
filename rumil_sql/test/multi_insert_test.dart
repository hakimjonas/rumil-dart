import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlMultiInsert multiInsertOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ast, isNotNull, reason: source);
  expect(parsed.ast!.body, isA<SqlMultiInsert>(), reason: source);
  expect(parsed.dml, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.metadata, isNull, reason: source);
  return parsed.ast!.body as SqlMultiInsert;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('multi-insert', () {
    test('two branches with a WITH prefix', () {
      final multi = multiInsertOf(
        'WITH s AS (SELECT 45 AS col)\n'
        'FROM s\n'
        'INSERT INTO cte_tbl SELECT col\n'
        'INSERT INTO cte_tbl2 SELECT col',
      );
      expect(multi.ctes, hasLength(1));
      expect(multi.ctesRecursive, isFalse);
      expect(multi.from.relations, hasLength(1));
      expect(multi.branches, hasLength(2));
      expect(multi.branches.first.target.joined, 'cte_tbl');
      expect(multi.branches.last.target.joined, 'cte_tbl2');
      expect(multi.branches.first.body, isA<SqlFromSelectBody>());
    });

    test('a WITH RECURSIVE prefix', () {
      final multi = multiInsertOf(
        'WITH RECURSIVE r(level) AS (\n'
        '    VALUES (0)\n'
        '    UNION ALL\n'
        '    SELECT level + 1 FROM r WHERE level < 9\n'
        ')\n'
        'FROM r\n'
        'INSERT INTO rt2 SELECT *\n'
        'INSERT INTO rt2 SELECT *',
      );
      expect(multi.ctesRecursive, isTrue);
      expect(multi.ctes.single.name, 'r');
      expect(multi.ctes.single.columns, ['level']);
      expect(multi.branches, hasLength(2));
      expect(
        (multi.branches.first.body as SqlFromSelectBody).select.items.single,
        isA<SqlStarItem>(),
      );
    });

    test('one branch and no CTE prefix', () {
      final multi = multiInsertOf('FROM s INSERT INTO t SELECT a');
      expect(multi.ctes, isEmpty);
      expect(multi.branches, hasLength(1));
      expect(multi.branches.single.target.joined, 't');
    });

    test('a partition spec and a column list', () {
      final multi = multiInsertOf(
        'FROM s INSERT INTO t PARTITION (ds=1) (a, b) SELECT a, b',
      );
      final branch = multi.branches.single;
      expect(branch.partition!.values.single.name.joined, 'ds');
      expect(branch.columns, ['a', 'b']);
    });

    test('a branch body with WHERE, ORDER BY, and LIMIT', () {
      final multi = multiInsertOf(
        'FROM s INSERT INTO t SELECT a WHERE b > 0 ORDER BY a LIMIT 1',
      );
      final body = multi.branches.single.body as SqlFromSelectBody;
      expect(body.select.where, isA<SqlBinary>());
      expect(body.orderBy, hasLength(1));
      expect(body.limit, isA<SqlLimitExpression>());
    });

    test('an explicit AS insert is a select-item alias', () {
      final multi = multiInsertOf(
        'FROM s INSERT INTO t SELECT a AS insert INSERT INTO u SELECT b',
      );
      expect(multi.branches, hasLength(2));
      final item =
          (multi.branches.first.body as SqlFromSelectBody).select.items.single;
      expect((item as SqlExpressionItem).alias, 'insert');
    });
  });

  group('multi-insert boundaries', () {
    test('a FROM-first query stays a query', () {
      final parsed = parseOk('FROM s SELECT a');
      expect(parsed.ast, isNotNull);
      expect(parsed.dml, isNull);
      expect(parsed.ast!.body, isA<SqlFromStatement>());
    });

    test('rejects a branch without a body', () {
      expectNotSuccess('FROM s INSERT INTO t');
    });

    test('rejects INSERT OVERWRITE inside a branch', () {
      expectNotSuccess('FROM s INSERT OVERWRITE t SELECT a');
    });

    test('keeps the WITH parse rejects', () {
      expectNotSuccess('WITH t() AS (SELECT 1) FROM t INSERT INTO u SELECT 1');
      expectNotSuccess(
        'WITH t(x) AS (SELECT 1), t(x) AS (SELECT 2) '
        'FROM t INSERT INTO u SELECT 1',
      );
    });

    test('an EXPLAIN wraps a multi-insert query', () {
      final parsed = parseOk('EXPLAIN FROM s INSERT INTO t SELECT a');
      expect(parsed.metadata, isA<SqlExplain>());
      final statement = (parsed.metadata! as SqlExplain).statement;
      expect(statement, isA<SqlQuery>());
      expect((statement as SqlQuery).body, isA<SqlMultiInsert>());
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t SELECT * FROM s').dml, isA<SqlInsert>());
      expect(parseOk('UPDATE t SET a = 1').dml, isA<SqlUpdate>());
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DECLARE a STRING').metadata, isA<SqlDeclare>());
      expect(parseOk('USE db').metadata, isA<SqlUse>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(parseOk('TRUNCATE TABLE t').metadata, isA<SqlTruncate>());
      expect(parseOk('RESET x').metadata, isA<SqlReset>());
      expect(parseOk('REFRESH TABLE t').metadata, isA<SqlRefresh>());
      expect(parseOk('CACHE TABLE t').metadata, isA<SqlCache>());
      expect(
        parseOk('ANALYZE TABLE t COMPUTE STATISTICS').metadata,
        isA<SqlAnalyze>(),
      );
      expect(parseOk("COMMENT ON TABLE t IS 'x'").metadata, isA<SqlComment>());
    });
  });
}
