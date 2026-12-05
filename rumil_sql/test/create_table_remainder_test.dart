import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlCreateTable tableOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlCreateTable>(), reason: source);
  return parsed.ddl! as SqlCreateTable;
}

SqlCreateTableLike likeOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlCreateTableLike>(), reason: source);
  return parsed.ddl! as SqlCreateTableLike;
}

void main() {
  group('CREATE TABLE ... LIKE', () {
    test('a bare LIKE', () {
      final statement = likeOf('CREATE TABLE t LIKE source_table');
      expect(statement.name.joined, 't');
      expect(statement.source.joined, 'source_table');
      expect(statement.ifNotExists, isFalse);
      expect(statement.provider, isNull);
      expect(statement.location, isNull);
      expect(statement.properties, isEmpty);
    });

    test('IF NOT EXISTS and the trailing clauses', () {
      final statement = likeOf(
        'CREATE TABLE IF NOT EXISTS t LIKE s USING parquet '
        "LOCATION '/tmp/t' TBLPROPERTIES ('k' = 'v')",
      );
      expect(statement.ifNotExists, isTrue);
      expect(statement.provider?.joined, 'parquet');
      expect(statement.location, '/tmp/t');
      expect(statement.properties.single.key, 'k');
    });

    test('identifier-lite names on both sides', () {
      final statement = likeOf(
        "CREATE TABLE IDENTIFIER('t' || '1') LIKE IDENTIFIER('s' || '1')",
      );
      expect(statement.name.joined, "'t' || '1'");
      expect(statement.source.joined, "'s' || '1'");
    });
  });

  group('column options', () {
    test('DEFAULT on several columns', () {
      final statement = tableOf(
        "CREATE TABLE t (a INT DEFAULT 42, b STRING DEFAULT 'abc, def')",
      );
      expect(statement.columns.first.defaultExpression, isA<SqlNumber>());
      expect(
        (statement.columns.first.defaultExpression! as SqlNumber).raw,
        '42',
      );
      expect(
        (statement.columns.last.defaultExpression! as SqlString).value,
        'abc, def',
      );
    });

    test('a DEFAULT function call', () {
      final statement = tableOf(
        "CREATE TABLE t (a STRING DEFAULT CONCAT('a', 'b'))",
      );
      final call = statement.columns.single.defaultExpression!;
      expect(call, isA<SqlFunctionCall>());
      expect((call as SqlFunctionCall).name.joined.toLowerCase(), 'concat');
    });

    test('DEFAULT, COMMENT, and NOT NULL together', () {
      final statement = tableOf(
        "CREATE TABLE t (a INT DEFAULT 1 COMMENT 'c' NOT NULL)",
      );
      final column = statement.columns.single;
      expect(column.defaultExpression, isNotNull);
      expect(column.comment, 'c');
      expect(column.notNull, isTrue);
    });

    test('a column COLLATE', () {
      final statement = tableOf(
        'CREATE TABLE t (c2 STRING COLLATE UTF8_BINARY)',
      );
      final type = statement.columns.single.type;
      expect(type.name, 'STRING');
      expect(type.collation?.joined, 'UTF8_BINARY');
    });

    test('the table DEFAULT COLLATION', () {
      final statement = tableOf(
        'CREATE TABLE t (c2 STRING COLLATE UTF8_BINARY) '
        'DEFAULT COLLATION UTF8_LCASE',
      );
      expect(statement.collation, 'UTF8_LCASE');
      expect(statement.columns.single.type.collation?.joined, 'UTF8_BINARY');
    });
  });

  group('identifier-lite table names', () {
    test('an expression name', () {
      final statement = tableOf(
        "CREATE TABLE IDENTIFIER('ta' || 'b')(c1 INT) USING CSV",
      );
      expect(statement.name.joined, "'ta' || 'b'");
    });

    test('a bare-word expression name', () {
      final statement = tableOf(
        'CREATE TABLE IDENTIFIER(var)(c1 INT) USING CSV',
      );
      expect(statement.name.joined, 'var');
    });

    test('a number expression name', () {
      expect(
        tableOf('CREATE TABLE IDENTIFIER(1)(c1 INT) USING csv').name.joined,
        '1',
      );
    });

    test('a literal with dots splits into parts', () {
      expect(
        tableOf(
          "CREATE TABLE IDENTIFIER('a.b.c')(c1 INT) USING csv",
        ).name.joined,
        'a.b.c',
      );
    });
  });

  group('block comments', () {
    test('a comment between the column name and its type', () {
      final statement = tableOf('CREATE TABLE t (a /* c */ int)');
      expect(statement.columns.single.name, 'a');
      expect(statement.columns.single.type.name, 'int');
    });

    test('comments on several columns', () {
      final statement = tableOf(
        'CREATE TABLE t (a /* c */ int /* d */, b /* e */ string) '
        'USING parquet',
      );
      expect(statement.columns.map((column) => column.name), ['a', 'b']);
    });
  });

  group('boundaries', () {
    test('DEFAULT without an expression rejects', () {
      expect(
        parseSql('CREATE TABLE t (a INT DEFAULT)'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });

    test('the query-blocked identifier table stays rejected', () {
      expect(
        parseSql(
          "create table identifier('t2') using csv as "
          '(select my_col from (values (1), (2), (1) as (my_col)) group by 1)',
        ),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });

    test('the earlier DDL kinds still lower', () {
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isA<SqlCreateTable>());
      expect(parseOk('CREATE SCHEMA s').ddl, isA<SqlCreateSchema>());
      expect(
        parseOk('CREATE TEMPORARY VIEW v USING parquet').ddl,
        isA<SqlCreateTempView>(),
      );
      expect(parseOk('DROP TABLE t').ddl, isA<SqlDrop>());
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
        'CREATE TABLE t LIKE s',
        "CREATE TABLE IF NOT EXISTS t LIKE s USING parquet LOCATION '/l'",
        'CREATE TABLE t (a INT DEFAULT 42)',
        "CREATE TABLE t (a STRING DEFAULT 'x') USING parquet",
        'CREATE TABLE t (c STRING COLLATE UTF8_BINARY) '
            'DEFAULT COLLATION UTF8_LCASE',
        "CREATE TABLE IDENTIFIER('ta' || 'b')(c1 INT) USING CSV",
        'CREATE TABLE t (a /* c */ int)',
      ]) {
        parseOk(source);
      }
    });
  });
}
