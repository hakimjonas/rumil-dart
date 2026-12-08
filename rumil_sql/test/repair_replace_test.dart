import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlRepair repairOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlRepair>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlRepair;
}

SqlCreateTable replaceOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlCreateTable>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  expect(parsed.metadata, isNull, reason: source);
  final table = parsed.ddl! as SqlCreateTable;
  expect(table.replace, isTrue, reason: source);
  return table;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('MSCK REPAIR TABLE and REPAIR TABLE', () {
    test('MSCK REPAIR TABLE a plain name', () {
      final repair = repairOf('MSCK REPAIR TABLE char_part');
      expect(repair.name.joined, 'char_part');
      expect(repair.msck, isTrue);
      expect(repair.action, isNull);
    });

    test('REPAIR TABLE an identifier-lite name', () {
      final repair = repairOf("REPAIR TABLE IDENTIFIER('ta' || 'b')");
      expect(repair.name.joined, "'ta' || 'b'");
      expect(repair.msck, isFalse);
      expect(repair.action, isNull);
    });

    test('the ADD, DROP, and SYNC PARTITIONS actions', () {
      expect(
        repairOf('REPAIR TABLE t ADD PARTITIONS').action,
        SqlRepairAction.add,
      );
      expect(
        repairOf('REPAIR TABLE t DROP PARTITIONS').action,
        SqlRepairAction.drop,
      );
      expect(
        repairOf('MSCK REPAIR TABLE t SYNC PARTITIONS').action,
        SqlRepairAction.sync,
      );
    });

    test('rejects the charter PARTITION shape and missing parts', () {
      // The pinned `(MSCK)? REPAIR TABLE` rule has no `PARTITION (...)`.
      expectNotSuccess('REPAIR TABLE t PARTITION (ds=1)');
      expectNotSuccess('MSCK REPAIR TABLE t PARTITION (ds=1)');
      expectNotSuccess('REPAIR TABLE');
      expectNotSuccess('MSCK REPAIR');
    });
  });

  group('REPLACE TABLE', () {
    test('the labelled columns and USING provider', () {
      final table = replaceOf(
        "REPLACE TABLE IDENTIFIER('identifier_clauses.' || 'tab')(c1 INT) "
        'USING CSV',
      );
      expect(table.name.joined, "'identifier_clauses.' || 'tab'");
      expect(table.columns, hasLength(1));
      expect(table.columns.single.name, 'c1');
      expect(table.provider!.joined, 'CSV');
      expect(table.ifNotExists, isFalse);
      expect(table.query, isNull);
    });

    test('a plain name and a column list', () {
      final table = replaceOf('REPLACE TABLE t (a INT)');
      expect(table.name.joined, 't');
      expect(table.columns.single.name, 'a');
    });

    test('the CREATE TABLE clauses', () {
      final table = replaceOf(
        'REPLACE TABLE t (a INT) USING parquet PARTITIONED BY (a) '
        'COMMENT \'c\' LOCATION \'/tmp/x\' TBLPROPERTIES (p "q")',
      );
      expect(table.provider!.joined, 'parquet');
      expect(table.partitionBy, hasLength(1));
      expect(table.comment, 'c');
      expect(table.location, '/tmp/x');
      expect(table.properties.single.key, 'p');
    });

    test('an AS query and a bare query', () {
      expect(replaceOf('REPLACE TABLE t AS SELECT 1').query, isA<SqlQuery>());
      expect(replaceOf('REPLACE TABLE t SELECT 1').query, isA<SqlQuery>());
    });

    test('CREATE TABLE keeps replace false', () {
      final parsed = parseOk('CREATE TABLE t (a INT)');
      final table = parsed.ddl! as SqlCreateTable;
      expect(table.replace, isFalse);
      expect(table.toString(), isNot(contains('replace')));
    });

    test('rejects a missing name and CREATE OR REPLACE', () {
      expectNotSuccess('REPLACE TABLE');
      // The pinned `(CREATE OR)? REPLACE TABLE` header also allows the CREATE
      // OR spelling; it is outside this increment.
      expectNotSuccess('CREATE OR REPLACE TABLE t (a INT)');
    });
  });

  group('boundaries', () {
    test('EXPLAIN wraps both new forms', () {
      final repair = parseOk('EXPLAIN REPAIR TABLE t').metadata! as SqlExplain;
      expect(repair.statement, isA<SqlRepair>());
      final replace =
          parseOk('EXPLAIN REPLACE TABLE t (a INT)').metadata! as SqlExplain;
      expect(replace.statement, isA<SqlCreateTable>());
      expect((replace.statement as SqlCreateTable).replace, isTrue);
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(
        parseOk('WITH s AS (SELECT 1) FROM s INSERT INTO t SELECT 1').ast!.body,
        isA<SqlMultiInsert>(),
      );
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
