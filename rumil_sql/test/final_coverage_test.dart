import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlMetadata metadataOf(String source) {
  final metadata = parseOk(source).metadata;
  expect(metadata, isNotNull, reason: source);
  return metadata!;
}

void main() {
  group('SET and RESET configuration', () {
    test('a double-quoted key and a backticked value', () {
      final set = metadataOf('SET "key" = `value`') as SqlSet;
      expect(set.key, 'key');
      expect(set.value, 'value');

      final keyOnly = metadataOf('SET "key"') as SqlSet;
      expect(keyOnly.key, 'key');
      expect(keyOnly.value, isNull);

      final reset = metadataOf('RESET "key"') as SqlReset;
      expect(reset.key, 'key');
    });

    test('SET ROLE is rejected', () {
      expectRejected('SET ROLE admin');
    });
  });

  group('SET NULL', () {
    test('SET NULL is the nullable side', () {
      final alter =
          parseOk('ALTER TABLE t ALTER COLUMN a SET NULL').ddl as SqlAlterTable;
      final action = (alter.operation as SqlAlterColumnActions).actions.single;
      expect(action.nullAction, SqlAlterNullAction.dropNotNull);
    });
  });

  group('extra statements', () {
    test('SET CATALOG and ANALYZE TABLES', () {
      expect(metadataOf('SET CATALOG c'), isA<SqlExtraStatement>());
      expect(
        metadataOf('ANALYZE TABLES COMPUTE STATISTICS'),
        isA<SqlExtraStatement>(),
      );
    });

    test('the ALTER TABLE remainder', () {
      for (final source in [
        'ALTER TABLE t REPLACE COLUMNS (a INT, b STRING)',
        'ALTER TABLE t DROP IF EXISTS PARTITION (a = 1) PURGE',
        'ALTER TABLE t RECOVER PARTITIONS',
        'ALTER TABLE t CLUSTER BY (a, b)',
        'ALTER TABLE t CLUSTER BY NONE',
        'ALTER TABLE t DEFAULT COLLATION c',
        'ALTER TABLE t ADD CONSTRAINT pk PRIMARY KEY (a)',
        'ALTER TABLE t DROP CONSTRAINT IF EXISTS pk CASCADE',
      ]) {
        expect(metadataOf(source), isA<SqlExtraStatement>(), reason: source);
      }
    });

    test('the cursor forms', () {
      for (final source in [
        'DECLARE c CURSOR FOR SELECT 1',
        'OPEN c',
        'OPEN c USING (1, 2)',
        'FETCH NEXT FROM c INTO a, b',
        'CLOSE c',
      ]) {
        expect(metadataOf(source), isA<SqlExtraStatement>(), reason: source);
      }
    });

    test('the SHOW and DESCRIBE remainder', () {
      for (final source in [
        'SHOW FUNCTIONS',
        'SHOW FUNCTIONS FROM ns',
        "SHOW CATALOGS LIKE 'c*'",
        "SHOW COLLATIONS LIKE 'u*'",
        'SHOW PROCEDURES FROM ns',
        'DESCRIBE PROCEDURE p',
      ]) {
        expect(metadataOf(source), isA<SqlExtraStatement>(), reason: source);
      }
    });

    test('LOAD DATA, ADD/LIST, DROP INDEX, and CALL', () {
      for (final source in [
        "LOAD DATA LOCAL INPATH '/x' OVERWRITE INTO TABLE t PARTITION (a = 1)",
        "ADD JAR '/x'",
        "LIST FILE '/x'",
        'DROP INDEX IF EXISTS i ON TABLE t',
        'CALL f(1, 2)',
      ]) {
        expect(metadataOf(source), isA<SqlExtraStatement>(), reason: source);
      }
    });

    test('a metric view over a code literal', () {
      final view = metadataOf(r'CREATE VIEW v AS $$select 1$$');
      expect(view, isA<SqlExtraStatement>());
    });

    test('pipeline datasets and flows', () {
      for (final source in [
        'CREATE MATERIALIZED VIEW v (a INT) USING parquet AS SELECT 1',
        'CREATE STREAMING TABLE t AS SELECT 1',
        "CREATE FLOW f COMMENT 'c' AS INSERT INTO t SELECT 1",
      ]) {
        expect(metadataOf(source), isA<SqlExtraStatement>(), reason: source);
      }
    });

    test('the Hive native commands are rejected', () {
      for (final source in [
        'CREATE ROLE r',
        'LOCK TABLE t',
        'SHOW ROLES',
        'ALTER TABLE t TOUCH',
        'DFS',
      ]) {
        expectRejected(source);
      }
    });

    test('the NAMESPACE spelling and the partitioned change column', () {
      for (final source in [
        'CREATE NAMESPACE x',
        "ALTER NAMESPACE x SET PROPERTIES (k = 'v')",
        'DROP NAMESPACE IF EXISTS x CASCADE',
        'ALTER TABLE t PARTITION (a = 1) CHANGE COLUMN a INT AFTER b',
      ]) {
        expect(parseOk(source), isNotNull, reason: source);
      }
    });
  });
}
