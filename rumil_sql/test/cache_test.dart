import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlCache cacheOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlCache>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlCache;
}

SqlUncache uncacheOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlUncache>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlUncache;
}

SqlClearCache clearCacheOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlClearCache>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlClearCache;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('CACHE TABLE', () {
    test('a plain name', () {
      final cache = cacheOf('CACHE TABLE db.t');
      expect(cache.name.parts, ['db', 't']);
      expect(cache.options, isEmpty);
      expect(cache.query, isNull);
    });

    test('an identifier-lite name', () {
      final cache = cacheOf("CACHE TABLE IDENTIFIER('ta' || 'b')");
      expect(cache.name.joined, "'ta' || 'b'");
      expect(cache.query, isNull);
    });

    test('lower case', () {
      expect(cacheOf('cache table t').name.joined, 't');
    });

    test('an AS query', () {
      final cache = cacheOf('CACHE TABLE t AS SELECT a FROM s');
      expect(cache.query, isA<SqlQuery>());
      expect((cache.query!.body as SqlSelect).items, hasLength(1));
    });

    test('a parenthesized AS query', () {
      final cache = cacheOf(
        "cache table identifier('t1') as "
        '(select my_col from (values (1), (2), (1) as (my_col)) group by 1)',
      );
      expect(cache.name.joined, 't1');
      expect(cache.query!.body, isA<SqlParenthesizedQuery>());
    });

    test('a query without AS', () {
      expect(cacheOf('CACHE TABLE t SELECT 1').query, isA<SqlQuery>());
    });

    test('OPTIONS entries', () {
      final cache = cacheOf('CACHE TABLE t OPTIONS (k1 "v1", k2 = "v2")');
      expect(cache.options, hasLength(2));
      expect(cache.options.first.key, 'k1');
      expect(cache.options.first.value, 'v1');
      expect(cache.options.first.hasEquals, isFalse);
      expect(cache.options.last.key, 'k2');
      expect(cache.options.last.hasEquals, isTrue);
    });

    test('OPTIONS and an AS query', () {
      final cache = cacheOf('CACHE TABLE t OPTIONS (k1 "v1") AS SELECT 1');
      expect(cache.options, hasLength(1));
      expect(cache.query, isA<SqlQuery>());
    });
  });

  group('UNCACHE TABLE', () {
    test('a plain name', () {
      final uncache = uncacheOf('UNCACHE TABLE db.t');
      expect(uncache.name.parts, ['db', 't']);
      expect(uncache.ifExists, isFalse);
    });

    test('an identifier-lite name', () {
      expect(
        uncacheOf("UNCACHE TABLE IDENTIFIER('ta' || 'b')").name.joined,
        "'ta' || 'b'",
      );
    });

    test('IF EXISTS', () {
      expect(uncacheOf('UNCACHE TABLE IF EXISTS t').ifExists, isTrue);
    });
  });

  group('CLEAR CACHE', () {
    test('bare', () {
      expect(clearCacheOf('CLEAR CACHE'), isA<SqlClearCache>());
    });
  });

  group('CACHE boundaries', () {
    test('rejects a missing name and a missing TABLE', () {
      expectNotSuccess('CACHE TABLE');
      expectNotSuccess('UNCACHE TABLE');
      expectNotSuccess('UNCACHE t');
    });

    test('rejects CACHE LAZY and a dangling AS', () {
      expectNotSuccess('CACHE LAZY TABLE t');
      expectNotSuccess('CACHE TABLE t AS');
      expectNotSuccess('CLEAR');
    });

    test('an EXPLAIN wraps a CACHE', () {
      final parsed = parseOk('EXPLAIN CACHE TABLE t');
      expect(parsed.metadata, isA<SqlExplain>());
      final explain = parsed.metadata! as SqlExplain;
      expect(explain.statement, isA<SqlCache>());
      expect((explain.statement as SqlCache).name.joined, 't');
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('UPDATE t SET a = 1').dml, isNotNull);
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DECLARE a STRING').metadata, isA<SqlDeclare>());
      expect(parseOk('USE db').metadata, isA<SqlUse>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(parseOk('TRUNCATE TABLE t').metadata, isA<SqlTruncate>());
      expect(parseOk('RESET x').metadata, isA<SqlReset>());
      expect(parseOk('REFRESH TABLE t').metadata, isA<SqlRefresh>());
      expect(
        parseOk('ANALYZE TABLE t COMPUTE STATISTICS').metadata,
        isA<SqlAnalyze>(),
      );
      expect(parseOk("COMMENT ON TABLE t IS 'x'").metadata, isA<SqlComment>());
    });
  });
}
