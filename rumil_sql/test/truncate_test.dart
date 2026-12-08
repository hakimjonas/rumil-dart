import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlTruncate truncateOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlTruncate>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlTruncate;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('TRUNCATE TABLE', () {
    test('a plain name', () {
      final truncate = truncateOf('TRUNCATE TABLE t');
      expect(truncate.name.joined, 't');
      expect(truncate.partition, isNull);
    });

    test('lower case', () {
      expect(truncateOf('truncate table t').name.joined, 't');
    });

    test('a dotted name', () {
      final truncate = truncateOf('TRUNCATE TABLE spark_catalog.default.t');
      expect(truncate.name.parts, ['spark_catalog', 'default', 't']);
    });

    test('an identifier-lite name', () {
      final truncate = truncateOf("TRUNCATE TABLE IDENTIFIER('ta' || 'b')");
      expect(truncate.name.joined, "'ta' || 'b'");
    });

    test('a partition spec', () {
      final truncate = truncateOf("TRUNCATE TABLE t PARTITION (c='Us', d=1)");
      expect(truncate.partition!.values, hasLength(2));
      expect(truncate.partition!.values.first.name.joined, 'c');
    });

    test('an EXPLAIN wraps a TRUNCATE', () {
      final parsed = parseOk('EXPLAIN TRUNCATE TABLE t');
      expect(parsed.metadata, isA<SqlExplain>());
      expect((parsed.metadata! as SqlExplain).statement, isA<SqlTruncate>());
    });

    test('rejects the missing TABLE and missing name', () {
      expectNotSuccess('TRUNCATE');
      expectNotSuccess('TRUNCATE t');
      expectNotSuccess('TRUNCATE TABLE');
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
      expect(truncateOf('TRUNCATE TABLE t').name.joined, 't');
    });
  });
}
