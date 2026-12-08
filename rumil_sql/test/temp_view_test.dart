import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlCreateTempView tempViewOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlCreateTempView>(), reason: source);
  return parsed.ddl! as SqlCreateTempView;
}

void main() {
  group('datasource temporary view', () {
    test('a plain temporary view with a provider', () {
      final view = tempViewOf('CREATE TEMPORARY VIEW v USING parquet');
      expect(view.name.joined, 'v');
      expect(view.provider.joined, 'parquet');
      expect(view.orReplace, isFalse);
      expect(view.global, isFalse);
      expect(view.columns, isEmpty);
      expect(view.options, isEmpty);
    });

    test('OR REPLACE', () {
      final view = tempViewOf(
        'CREATE OR REPLACE TEMPORARY VIEW v USING parquet',
      );
      expect(view.orReplace, isTrue);
    });

    test('GLOBAL TEMPORARY', () {
      final view = tempViewOf('CREATE GLOBAL TEMPORARY VIEW v USING parquet');
      expect(view.global, isTrue);
      expect(view.orReplace, isFalse);
    });

    test('the TEMP spelling', () {
      final view = tempViewOf('CREATE TEMP VIEW v USING parquet');
      expect(view.name.joined, 'v');
    });

    test('a typed column list', () {
      final view = tempViewOf(
        'CREATE TEMPORARY VIEW v(c1 INT, c2 STRING) USING parquet',
      );
      expect(view.columns.map((column) => column.name), ['c1', 'c2']);
      expect(view.columns.map((column) => column.type.name), ['INT', 'STRING']);
    });

    test('a backticked column name', () {
      final view = tempViewOf(
        'CREATE TEMPORARY VIEW v(a INT, `col 4` STRING) USING json',
      );
      expect(view.columns.map((column) => column.name), ['a', 'col 4']);
    });

    test('column NOT NULL and COMMENT', () {
      final view = tempViewOf(
        "CREATE TEMPORARY VIEW v(c1 INT NOT NULL COMMENT 'c') USING parquet",
      );
      final column = view.columns.single;
      expect(column.notNull, isTrue);
      expect(column.comment, 'c');
    });

    test('a dotted provider', () {
      final view = tempViewOf(
        'CREATE TEMPORARY VIEW v USING org.apache.spark.sql.sources.DDLScanSource',
      );
      expect(
        view.provider.joined,
        'org.apache.spark.sql.sources.DDLScanSource',
      );
    });

    test('OPTIONS with and without equals', () {
      final view = tempViewOf(
        'CREATE TEMPORARY VIEW v USING json OPTIONS ('
        "From '1', To '10', path = '/tmp/x')",
      );
      expect(view.options.map((option) => option.key), ['From', 'To', 'path']);
      expect(view.options.map((option) => option.value), ['1', '10', '/tmp/x']);
      expect(view.options.last.hasEquals, isTrue);
    });

    test('all flags, a column list, a provider, and options', () {
      final view = tempViewOf(
        'CREATE OR REPLACE GLOBAL TEMPORARY VIEW v(c1 INT) '
        "USING parquet OPTIONS ('k' = 'v')",
      );
      expect(view.orReplace, isTrue);
      expect(view.global, isTrue);
      expect(view.columns.single.name, 'c1');
      expect(view.provider.joined, 'parquet');
      expect(view.options.single.key, 'k');
    });
  });

  group('boundaries', () {
    test('IF NOT EXISTS rejects in the datasource form', () {
      expect(
        parseSql('CREATE TEMPORARY VIEW IF NOT EXISTS v USING parquet'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });

    test('a missing provider rejects', () {
      expectRejected('CREATE TEMPORARY VIEW v');
      expectRejected('CREATE TEMPORARY VIEW v USING');
    });

    test('a query-backed temporary view keeps its shape', () {
      final parsed = parseOk('CREATE TEMPORARY VIEW v AS SELECT 1');
      expect(parsed.ddl, isA<SqlCreateView>());
      expect(parsed.ddl, isNot(isA<SqlCreateTempView>()));
    });

    test('the earlier DDL kinds still lower', () {
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isA<SqlCreateTable>());
      expect(parseOk('CREATE SCHEMA s').ddl, isA<SqlCreateSchema>());
      expect(parseOk('DROP TABLE t').ddl, isA<SqlDrop>());
      expect(parseOk('ALTER TABLE t RENAME TO t1').ddl, isA<SqlAlterTable>());
    });

    test('a query still lowers to a query AST', () {
      final parsed = parseOk('SELECT 1');
      expect(parsed.ast, isNotNull);
      expect(parsed.ddl, isNull);
    });
  });

  group('round-trip', () {
    test('the sampled forms round-trip', () {
      for (final source in [
        'CREATE TEMPORARY VIEW v USING parquet',
        'CREATE OR REPLACE TEMPORARY VIEW v USING parquet',
        'CREATE GLOBAL TEMPORARY VIEW v USING parquet',
        'CREATE TEMP VIEW v(c1 INT) USING parquet',
        'CREATE TEMPORARY VIEW v(c1 INT, c2 STRING) USING parquet',
        'CREATE TEMPORARY VIEW v USING parquet OPTIONS (a 1)',
        'CREATE TEMPORARY VIEW v AS SELECT 1',
      ]) {
        parseOk(source);
      }
    });
  });
}
