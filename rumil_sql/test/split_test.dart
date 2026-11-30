import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

void main() {
  group('semicolons inside lexical contexts', () {
    test('single-quoted string', () {
      final statements = splitSqlStatements("SELECT ';' AS x; SELECT 2");
      expect(statements, hasLength(2));
      expect(statements.first.text, "SELECT ';' AS x");
      expect(statements.last.text, ' SELECT 2');
    });

    test('doubled quotes stay inside the string', () {
      final statements = splitSqlStatements("SELECT 'it''s; fine'; SELECT 2");
      expect(statements, hasLength(2));
      expect(statements.first.text, "SELECT 'it''s; fine'");
    });

    test('backslash escape stays inside the string', () {
      final statements = splitSqlStatements(r"SELECT 'a\';b'; SELECT 2");
      expect(statements, hasLength(2));
    });

    test('double-quoted string', () {
      final statements = splitSqlStatements('SELECT "a;b"; SELECT 2');
      expect(statements, hasLength(2));
      expect(statements.first.text, 'SELECT "a;b"');
    });

    test('backtick identifier with a semicolon', () {
      final statements = splitSqlStatements('SELECT `a;b`; SELECT 2');
      expect(statements, hasLength(2));
      expect(statements.first.text, 'SELECT `a;b`');
    });

    test('doubled backtick stays inside the identifier', () {
      final statements = splitSqlStatements('SELECT `a``;b`; SELECT 2');
      expect(statements, hasLength(2));
      expect(statements.first.text, 'SELECT `a``;b`');
    });

    test('line comment', () {
      final statements = splitSqlStatements('SELECT 1 -- a; b\n; SELECT 2');
      expect(statements, hasLength(2));
      expect(statements.first.text, 'SELECT 1 -- a; b\n');
    });

    test('line comment with a backslash-newline continuation', () {
      final statements = splitSqlStatements(
        'SELECT 1 -- a\\\n; still a comment\n; SELECT 2',
      );
      expect(statements, hasLength(2));
      expect(statements.first.text, contains('still a comment'));
    });

    test('block comment', () {
      final statements = splitSqlStatements('SELECT /* ; */ 1; SELECT 2');
      expect(statements, hasLength(2));
      expect(statements.first.text, 'SELECT /* ; */ 1');
    });

    test('dollar-quoted string', () {
      final statements = splitSqlStatements(r'SELECT $$a;b$$; SELECT 2');
      expect(statements, hasLength(2));
      expect(statements.first.text, r'SELECT $$a;b$$');
    });

    test('tagged dollar-quoted string', () {
      final statements = splitSqlStatements(r'SELECT $tag$a;b$tag$; SELECT 2');
      expect(statements, hasLength(2));
      expect(statements.first.text, r'SELECT $tag$a;b$tag$');
    });
  });

  group('statement boundaries', () {
    test('empty input has no statements', () {
      expect(splitSqlStatements(''), isEmpty);
      expect(splitSqlStatements('  \n\t '), isEmpty);
    });

    test('comment-only segments are not statements', () {
      expect(splitSqlStatements('-- a\n/* b */ ;'), isEmpty);
    });

    test('a trailing statement without a semicolon is kept', () {
      final statements = splitSqlStatements('SELECT 1; SELECT 2');
      expect(statements.map((s) => s.text), ['SELECT 1', ' SELECT 2']);
    });

    test('leading comments stay attached to the statement', () {
      final statements = splitSqlStatements('-- note\nSELECT 1;');
      expect(statements.single.text, '-- note\nSELECT 1');
    });

    test('indexes count only non-empty statements', () {
      final statements = splitSqlStatements(';;SELECT 1;; SELECT 2;');
      expect(statements.map((s) => s.index), [0, 1]);
    });
  });

  group('classification', () {
    test('maps the first keyword', () {
      expect(classifyStatement('SELECT 1'), SqlStatementClass.select);
      expect(
        classifyStatement('with x as (select 1) select * from x'),
        SqlStatementClass.withCte,
      );
      expect(
        classifyStatement('CREATE TABLE t (a INT)'),
        SqlStatementClass.ddl,
      );
      expect(
        classifyStatement('ALTER TABLE t ADD a INT'),
        SqlStatementClass.ddl,
      );
      expect(classifyStatement('DROP TABLE t'), SqlStatementClass.ddl);
      expect(
        classifyStatement('INSERT INTO t VALUES (1)'),
        SqlStatementClass.dml,
      );
      expect(classifyStatement('UPDATE t SET a = 1'), SqlStatementClass.dml);
      expect(classifyStatement('DELETE FROM t'), SqlStatementClass.dml);
      expect(
        classifyStatement('MERGE INTO t USING s ON t.a = s.a'),
        SqlStatementClass.dml,
      );
      expect(
        classifyStatement('SET spark.sql.ansi.enabled = true'),
        SqlStatementClass.set,
      );
      expect(classifyStatement('DESCRIBE TABLE t'), SqlStatementClass.describe);
      expect(classifyStatement('SHOW TABLES'), SqlStatementClass.describe);
      expect(classifyStatement('CACHE TABLE t'), SqlStatementClass.other);
    });

    test('skips leading comments and whitespace', () {
      expect(
        classifyStatement('\n -- note\n /* x */ select 1'),
        SqlStatementClass.select,
      );
    });

    test('WITH ... INSERT, UPDATE, DELETE, and MERGE are DML', () {
      for (final main in [
        'INSERT INTO t SELECT 1',
        'UPDATE t SET a = 1',
        'DELETE FROM t',
        'MERGE INTO t USING s ON t.a = s.a',
      ]) {
        expect(
          classifyStatement('WITH c AS (SELECT 1) $main'),
          SqlStatementClass.dml,
          reason: main,
        );
      }
    });

    test('WITH ... SELECT stays WITH', () {
      expect(
        classifyStatement('WITH c AS (SELECT 1) SELECT * FROM c'),
        SqlStatementClass.withCte,
      );
    });

    test('WITH RECURSIVE, column lists, and nested parentheses', () {
      expect(
        classifyStatement(
          'WITH RECURSIVE c(x) AS (SELECT 1), d AS (SELECT * FROM (SELECT 2) q) DELETE FROM t',
        ),
        SqlStatementClass.dml,
      );
      expect(
        classifyStatement(
          'WITH c(x) AS (SELECT 1), d(y) AS (SELECT 2) SELECT * FROM c',
        ),
        SqlStatementClass.withCte,
      );
    });

    test('a keyword inside a CTE string does not decide the class', () {
      expect(
        classifyStatement("WITH c AS (SELECT 'INSERT' AS x) SELECT * FROM c"),
        SqlStatementClass.withCte,
      );
    });

    test('query class contains SELECT and WITH', () {
      expect(SqlStatementClass.select.isQuery, isTrue);
      expect(SqlStatementClass.withCte.isQuery, isTrue);
      expect(SqlStatementClass.ddl.isQuery, isFalse);
      expect(SqlStatementClass.withCte.label, 'with');
      expect(SqlStatementClass.select.label, 'select');
    });

    test('empty or punctuation-only text is other', () {
      expect(classifyStatement(''), SqlStatementClass.other);
      expect(classifyStatement('-- only a comment\n'), SqlStatementClass.other);
      expect(classifyStatement('('), SqlStatementClass.other);
    });
  });
}
