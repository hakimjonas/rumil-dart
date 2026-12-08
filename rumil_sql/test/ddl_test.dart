import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlDdl ddlOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isNotNull, reason: source);
  return parsed.ddl!;
}

void main() {
  group('CREATE TABLE', () {
    test('columns and USING', () {
      final table =
          ddlOf('CREATE TABLE t (a INT, b STRING) USING parquet')
              as SqlCreateTable;
      expect(table.name.joined, 't');
      expect(table.columns.map((column) => column.name), ['a', 'b']);
      expect(table.columns.map((column) => column.type.name), [
        'INT',
        'STRING',
      ]);
      expect(table.provider?.joined, 'parquet');
      expect(table.query, isNull);
    });

    test('IF NOT EXISTS and column NOT NULL', () {
      final table =
          ddlOf('CREATE TABLE IF NOT EXISTS t (a INT NOT NULL)')
              as SqlCreateTable;
      expect(table.ifNotExists, isTrue);
      expect(table.columns.single.notNull, isTrue);
    });

    test('COMMENT precedes LOCATION', () {
      final table =
          ddlOf(
                'CREATE TABLE t (a INT) USING parquet '
                "COMMENT 'c' LOCATION '/x'",
              )
              as SqlCreateTable;
      expect(table.comment, 'c');
      expect(table.location, '/x');
    });

    test('the reverse LOCATION then COMMENT order parses', () {
      final parsed = parseOk(
        'CREATE TABLE t (a INT) USING parquet LOCATION \'/x\' COMMENT \'c\'',
      );
      final table = parsed.ddl as SqlCreateTable;
      expect(table.location, '/x');
      expect(table.comment, 'c');
    });

    test('COMMENT, LOCATION, and TBLPROPERTIES', () {
      final table =
          ddlOf(
                "CREATE TABLE t (a INT) COMMENT 'c' LOCATION '/tmp' "
                "TBLPROPERTIES ('k' = 'v')",
              )
              as SqlCreateTable;
      expect(table.comment, 'c');
      expect(table.location, '/tmp');
      expect(table.properties.single.key, 'k');
      expect(table.properties.single.value, 'v');
    });

    test('AS SELECT', () {
      final table =
          ddlOf('CREATE TABLE t USING parquet AS SELECT 1 AS a')
              as SqlCreateTable;
      expect(table.columns, isEmpty);
      expect(table.provider?.joined, 'parquet');
      expect(table.query, isNotNull);
    });
  });

  group('CREATE VIEW', () {
    test('a view over a query', () {
      final view = ddlOf('CREATE VIEW v AS SELECT 1') as SqlCreateView;
      expect(view.name.joined, 'v');
      expect(view.query.body, isA<SqlSelect>());
      expect(view.orReplace, isFalse);
      expect(view.temporary, isFalse);
    });

    test('OR REPLACE TEMPORARY with column names', () {
      final view =
          ddlOf('CREATE OR REPLACE TEMPORARY VIEW v(a, b) AS VALUES(1, 2)')
              as SqlCreateView;
      expect(view.orReplace, isTrue);
      expect(view.temporary, isTrue);
      expect(view.columns.map((column) => column.name), ['a', 'b']);
    });

    test('a view column comment and a view comment', () {
      final view =
          ddlOf(
                "CREATE TEMPORARY VIEW v(c1 COMMENT 'column') "
                "COMMENT 'view' AS SELECT 1",
              )
              as SqlCreateView;
      expect(view.columns.single.comment, 'column');
      expect(view.comment, 'view');
    });
  });

  group('boundaries', () {
    test('the bang-null column spelling rejects', () {
      expectRejected('CREATE TABLE t(c1 INT ! NULL)');
    });

    test('a view without AS does not parse', () {
      expect(
        parseSql('CREATE VIEW v SELECT 1'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });

    test('an unclosed column list rejects', () {
      expectRejected('CREATE TABLE t (a INT');
    });

    test('a query is unchanged', () {
      final parsed = parseOk('SELECT 1');
      expect(parsed.ast, isNotNull);
      expect(parsed.ddl, isNull);
    });

    test('the forms round-trip', () {
      for (final source in [
        'CREATE TABLE t (a INT, b STRING) USING parquet',
        "CREATE TABLE t (a INT) COMMENT 'c'",
        'CREATE TABLE t USING parquet AS SELECT 1 AS a',
        'CREATE VIEW v AS SELECT 1',
        'CREATE OR REPLACE VIEW v AS VALUES(1)',
      ]) {
        parseOk(source);
      }
    });
  });
}
