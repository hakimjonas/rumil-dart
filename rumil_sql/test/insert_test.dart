import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlInsert insertOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.dml, isA<SqlInsert>(), reason: source);
  return parsed.dml! as SqlInsert;
}

void main() {
  group('INSERT INTO', () {
    test('VALUES', () {
      final insert = insertOf('INSERT INTO t VALUES (1, 2)');
      expect(insert.overwrite, isFalse);
      expect(insert.target.joined, 't');
      expect(insert.query.body, isA<SqlInlineTableQuery>());
      expect((insert.query.body as SqlInlineTableQuery).rows, hasLength(1));
    });

    test('SELECT', () {
      final insert = insertOf('INSERT INTO t SELECT a FROM s');
      expect(insert.overwrite, isFalse);
      expect(insert.query.body, isA<SqlSelect>());
    });

    test('TABLE and identifier-lite target', () {
      expect(insertOf('INSERT INTO TABLE t VALUES (1)').target.joined, 't');
      expect(
        insertOf(
          "INSERT INTO IDENTIFIER('ta' || 'b') VALUES (1)",
        ).target.joined,
        "'ta' || 'b'",
      );
    });

    test('a partition spec', () {
      final insert = insertOf(
        "INSERT INTO TABLE t PARTITION (ds='2017-08-01', hr=10) "
        "VALUES ('k1', 100)",
      );
      final spec = insert.partition!;
      expect(spec.values.map((value) => value.name.joined), ['ds', 'hr']);
      expect((spec.values.first.value! as SqlString).value, '2017-08-01');
      expect((spec.values.last.value! as SqlNumber).raw, '10');
    });

    test('a column list', () {
      final insert = insertOf('INSERT INTO t(a, b) VALUES (1, 2)');
      expect(insert.columns, ['a', 'b']);
    });

    test('IF NOT EXISTS and BY NAME', () {
      expect(
        insertOf('INSERT INTO t IF NOT EXISTS VALUES (1)').ifNotExists,
        isTrue,
      );
      expect(insertOf('INSERT INTO t BY NAME SELECT a FROM s').byName, isTrue);
    });
  });

  group('INSERT OVERWRITE', () {
    test('VALUES and SELECT', () {
      final values = insertOf('INSERT OVERWRITE TABLE t VALUES (1)');
      expect(values.overwrite, isTrue);
      final select = insertOf('INSERT OVERWRITE t SELECT a FROM s');
      expect(select.overwrite, isTrue);
    });

    test('a partition spec and a column list', () {
      final insert = insertOf(
        "INSERT OVERWRITE TABLE t PARTITION (ds='x') (a, b) "
        'SELECT a, b FROM s',
      );
      expect(insert.overwrite, isTrue);
      expect(insert.partition!.values.single.name.joined, 'ds');
      expect(insert.columns, ['a', 'b']);
    });
  });

  group('WITH prefix', () {
    test('a CTE before INSERT', () {
      final insert = insertOf(
        'WITH s AS (SELECT 43 AS col) '
        'INSERT INTO cte_tbl SELECT * FROM s',
      );
      expect(insert.ctes.single.name, 's');
      expect(insert.ctesRecursive, isFalse);
      expect(insert.query.body, isA<SqlSelect>());
    });

    test('a recursive CTE before INSERT', () {
      final insert = insertOf(
        'WITH RECURSIVE r(level) AS (VALUES (0)) '
        'INSERT INTO rt SELECT * FROM r',
      );
      expect(insert.ctes.single.name, 'r');
      expect(insert.ctes.single.columns, ['level']);
      expect(insert.ctesRecursive, isTrue);
    });

    test('a CTE inside the INSERT query', () {
      final insert = insertOf(
        'INSERT INTO cte_tbl WITH s AS (SELECT 44 AS col) SELECT * FROM s',
      );
      expect(insert.ctes, isEmpty);
      expect(insert.query.body, isA<SqlWith>());
    });
  });

  group('boundaries', () {
    test('a missing source rejects', () {
      expect(
        parseSql('INSERT INTO t'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
      expect(
        parseSql('INSERT INTO'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });

    test('the other DML forms parse as their own nodes, not inserts', () {
      for (final source in [
        'DELETE FROM t',
        'UPDATE t SET a = 1',
        'MERGE INTO t USING s ON t.a = s.a '
            'WHEN MATCHED THEN UPDATE SET a = 1',
      ]) {
        expect(parseOk(source).dml, isNot(isA<SqlInsert>()), reason: source);
      }
    });

    test('the multi-insert form is its own query body', () {
      final parsed = parseOk(
        'FROM s INSERT INTO t SELECT a INSERT INTO u SELECT b',
      );
      expect(parsed.ast!.body, isA<SqlMultiInsert>());
      expect(parsed.dml, isNull);
    });

    test('the directory form lowers to SqlInsertDirectory', () {
      final parsed = parseOk("INSERT OVERWRITE DIRECTORY '/tmp/x' SELECT 1");
      final insert = parsed.dml as SqlInsertDirectory;
      expect(insert.local, isFalse);
      expect(insert.path, '/tmp/x');
      expect(insert.tableProvider, isNull);
    });

    test('the earlier DDL and query forms still lower', () {
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isA<SqlCreateTable>());
      expect(parseOk('SELECT 1').ast, isNotNull);
    });
  });

  group('round-trip', () {
    test('the sampled forms round-trip', () {
      for (final source in [
        'INSERT INTO t VALUES (1, 2)',
        'INSERT INTO t SELECT a FROM s',
        "INSERT INTO TABLE t PARTITION (ds='x', hr=1) VALUES (1)",
        'INSERT INTO t(a, b) VALUES (1, 2)',
        'INSERT INTO t IF NOT EXISTS VALUES (1)',
        'INSERT INTO t BY NAME SELECT a FROM s',
        'INSERT OVERWRITE TABLE t VALUES (1)',
        "INSERT OVERWRITE t PARTITION (ds='x') SELECT a FROM s",
        'WITH s AS (SELECT 1) INSERT INTO t SELECT * FROM s',
        'INSERT INTO t WITH s AS (SELECT 1) SELECT * FROM s',
      ]) {
        parseOk(source);
      }
    });
  });
}
