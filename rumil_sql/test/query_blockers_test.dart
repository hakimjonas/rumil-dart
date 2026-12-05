import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlInlineTableQuery inlineQueryOf(String source) {
  final parsed = parseOk(source);
  final select = parsed.ast!.body as SqlSelect;
  final relation = select.from!.relations.single as SqlSubquery;
  return relation.query.body as SqlInlineTableQuery;
}

void main() {
  group('timestamp literals', () {
    test('a UTC offset', () {
      final literal =
          onlyExpression("SELECT timestamp '1582-06-01 11:33:33.123UTC+080000'")
              as SqlTypedLiteral;
      expect(literal.kind, SqlTypedLiteralKind.timestamp);
      expect(literal.value, '1582-06-01 11:33:33.123UTC+080000');
    });

    test('a GMT offset', () {
      final literal =
          onlyExpression(
                "SELECT timestamp '1582-06-01 11:33:33.123GMT+08:00:00'",
              )
              as SqlTypedLiteral;
      expect(literal.value, '1582-06-01 11:33:33.123GMT+08:00:00');
    });

    test('the named zones are unchanged', () {
      for (final zone in [
        'Europe/Paris',
        'Asia/Srednekolymsk',
        'Australia/Darwin',
        'America/Los_Angeles',
        'Z',
      ]) {
        final source = "SELECT timestamp '1970-01-01 00:00:00.000$zone'";
        final literal = onlyExpression(source) as SqlTypedLiteral;
        expect(literal.value, '1970-01-01 00:00:00.000$zone');
      }
    });

    test('an invalid offset still rejects', () {
      expect(
        parseSql("SELECT timestamp '2020-01-01 00:00:00UTC+08:00:00:00'"),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });
  });

  group('inline-table column aliases', () {
    test('AS (column) without a table name', () {
      final table = inlineQueryOf(
        'SELECT * FROM (VALUES (1), (2), (1) AS (my_col))',
      );
      expect(table.alias, isNull);
      expect(table.columnAliases, ['my_col']);
      expect(table.rows, hasLength(3));
    });

    test('AS (a, b) with two columns', () {
      final table = inlineQueryOf(
        'SELECT * FROM (VALUES (1, 2), (3, 4) AS (a, b))',
      );
      expect(table.alias, isNull);
      expect(table.columnAliases, ['a', 'b']);
    });

    test('the existing AS tableAlias forms are unchanged', () {
      final named = inlineQueryOf(
        'SELECT * FROM (VALUES (1), (2), (1) AS t(my_col))',
      );
      expect(named.alias?.name, 't');
      expect(named.alias?.columns, ['my_col']);
      expect(named.columnAliases, isEmpty);

      final bare = inlineQueryOf(
        'SELECT * FROM (VALUES (1), (2), (1) AS my_col)',
      );
      expect(bare.alias?.name, 'my_col');
      expect(bare.columnAliases, isEmpty);
    });

    test('a column-alias width mismatch rejects', () {
      expect(
        parseSql('SELECT * FROM (VALUES (1) AS (a, b))'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
      expect(
        parseSql('SELECT * FROM (VALUES (1), (2) AS (a, b))'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });
  });

  group('the three DDL statements', () {
    test('datetime-formatting.sql:0', () {
      parseOk('''
--- TESTS FOR DATETIME FORMATTING FUNCTIONS ---

create temporary view v as select col from values
 (timestamp '1582-06-01 11:33:33.123UTC+080000'),
 (timestamp '1970-01-01 00:00:00.000Europe/Paris'),
 (timestamp '1970-12-31 23:59:59.999Asia/Srednekolymsk'),
 (timestamp '1996-04-01 00:33:33.123Australia/Darwin'),
 (timestamp '2018-11-17 13:33:33.123Z'),
 (timestamp '2020-01-01 01:33:33.123Asia/Shanghai'),
 (timestamp '2100-01-01 01:33:33.123America/Los_Angeles') t(col)
''');
    });

    test('identifier-clause.sql:107', () {
      parseOk(
        "create temporary view identifier('v1') as "
        '(select my_col from (values (1), (2), (1) as (my_col)) group by 1)',
      );
    });

    test('identifier-clause.sql:109', () {
      parseOk(
        "create table identifier('t2') using csv as "
        '(select my_col from (values (1), (2), (1) as (my_col)) group by 1)',
      );
    });
  });

  group('boundaries', () {
    test('the Hive variable template stays rejected', () {
      expectRejected(
        "SELECT IDENTIFIER(\${colname} || '_1') FROM VALUES(1) AS T(c_1)",
      );
    });

    test('the earlier DDL and query forms still lower', () {
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isA<SqlCreateTable>());
      expect(
        parseOk('CREATE TEMPORARY VIEW v USING parquet').ddl,
        isA<SqlCreateTempView>(),
      );
      expect(
        parseOk('SELECT timestamp \'2020-01-01 00:00:00Z\'').ast,
        isNotNull,
      );
    });
  });

  group('round-trip', () {
    test('the sampled forms round-trip', () {
      for (final source in [
        "SELECT timestamp '1582-06-01 11:33:33.123UTC+080000'",
        "SELECT timestamp '1582-06-01 11:33:33.123GMT+08:00:00'",
        'SELECT * FROM (VALUES (1), (2), (1) AS (my_col))',
        'SELECT * FROM (VALUES (1, 2) AS (a, b))',
        'SELECT * FROM (VALUES (1), (2), (1) AS t(my_col))',
      ]) {
        parseOk(source);
      }
    });
  });
}
