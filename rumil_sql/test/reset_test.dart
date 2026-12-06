import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlReset resetOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlReset>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlReset;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('RESET', () {
    test('a dotted key', () {
      expect(
        resetOf('RESET spark.sql.defaultPath').key,
        'spark.sql.defaultPath',
      );
    });

    test('a simple key', () {
      expect(resetOf('RESET x').key, 'x');
    });

    test('lower case', () {
      expect(
        resetOf('reset spark.sql.ansi.enabled').key,
        'spark.sql.ansi.enabled',
      );
    });

    test('bare RESET', () {
      expect(resetOf('RESET').key, isNull);
    });

    test('an EXPLAIN wraps a RESET', () {
      final parsed = parseOk('EXPLAIN RESET spark.sql.ansi.enabled');
      expect(parsed.metadata, isA<SqlExplain>());
      expect((parsed.metadata! as SqlExplain).statement, isA<SqlReset>());
    });

    test('rejects a key outside the configuration-key pattern', () {
      expectNotSuccess('RESET bad-key');
      expectNotSuccess('RESET a b');
      expectNotSuccess('RESET a=1');
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DECLARE a STRING').metadata, isA<SqlDeclare>());
      expect(parseOk('USE db').metadata, isA<SqlUse>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(parseOk('EXPLAIN SELECT 1').metadata, isA<SqlExplain>());
      expect(parseOk('TRUNCATE TABLE t').metadata, isA<SqlTruncate>());
      expect(resetOf('RESET x').key, 'x');
    });
  });
}
