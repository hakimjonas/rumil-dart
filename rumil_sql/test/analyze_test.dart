import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlAnalyze analyzeOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlAnalyze>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlAnalyze;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('ANALYZE TABLE', () {
    test('the plain form', () {
      final analyze = analyzeOf('ANALYZE TABLE t COMPUTE STATISTICS');
      expect(analyze.name.joined, 't');
      expect(analyze.partition, isNull);
      expect(analyze.scope, SqlAnalyzeScope.table);
      expect(analyze.noscan, isFalse);
    });

    test('a partition spec with values', () {
      final analyze = analyzeOf(
        "ANALYZE TABLE t PARTITION (ds='2017-08-01', hr=10) COMPUTE STATISTICS",
      );
      expect(analyze.partition!.values, hasLength(2));
      expect(analyze.partition!.values.first.name.joined, 'ds');
    });

    test('a dynamic partition spec', () {
      final analyze = analyzeOf(
        'ANALYZE TABLE t PARTITION (ds, hr) COMPUTE STATISTICS',
      );
      expect(analyze.partition!.values, hasLength(2));
      expect(analyze.partition!.values.every((v) => v.value == null), isTrue);
    });

    test('FOR ALL COLUMNS', () {
      final analyze = analyzeOf(
        'ANALYZE TABLE t COMPUTE STATISTICS FOR ALL COLUMNS',
      );
      expect(analyze.scope, SqlAnalyzeScope.allColumns);
      expect(analyze.columns, isEmpty);
    });

    test('FOR COLUMNS', () {
      final analyze = analyzeOf(
        'ANALYZE TABLE t COMPUTE STATISTICS FOR COLUMNS a, b',
      );
      expect(analyze.scope, SqlAnalyzeScope.columns);
      expect(analyze.columns, ['a', 'b']);
    });

    test('an identifier-lite name', () {
      final analyze = analyzeOf(
        "ANALYZE TABLE IDENTIFIER('ta' || 'b') COMPUTE STATISTICS",
      );
      expect(analyze.name.joined, "'ta' || 'b'");
    });

    test('NOSCAN', () {
      expect(
        analyzeOf('ANALYZE TABLE t COMPUTE STATISTICS NOSCAN').noscan,
        isTrue,
      );
      expect(
        analyzeOf('ANALYZE TABLE t COMPUTE STATISTICS noscan').noscan,
        isTrue,
      );
    });

    test('rejects a non-NOSCAN simple identifier and the missing TABLE', () {
      expectNotSuccess('ANALYZE TABLE t COMPUTE STATISTICS foo');
      expectNotSuccess('ANALYZE t COMPUTE STATISTICS');
      expectNotSuccess('ANALYZE TABLE t');
    });

    test('ANALYZE TABLES is the table-list form', () {
      final metadata = parseOk('ANALYZE TABLES COMPUTE STATISTICS').metadata;
      expect(metadata, isA<SqlExtraStatement>());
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
      expect(parseOk('RESET x').metadata, isA<SqlReset>());
      expect(analyzeOf('ANALYZE TABLE t COMPUTE STATISTICS').name.joined, 't');
    });
  });
}
