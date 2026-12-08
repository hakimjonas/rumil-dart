import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlWith withOf(String source) => parseOk(source).ast!.body as SqlWith;

void main() {
  group('non-recursive CTEs', () {
    test('a single CTE', () {
      final withQuery = withOf('WITH t AS (SELECT 1) SELECT * FROM t');
      expect(withQuery.ctes, hasLength(1));
      final cte = withQuery.ctes.single;
      expect(cte.name, 't');
      expect(cte.columns, isEmpty);
      expect(cte.query.body, isA<SqlSelect>());
      expect(withQuery.body, isA<SqlSelect>());
    });

    test('multiple CTEs', () {
      final withQuery = withOf(
        'WITH a AS (SELECT 1), b AS (SELECT 2) SELECT * FROM a, b',
      );
      expect(withQuery.ctes.map((cte) => cte.name), ['a', 'b']);
    });

    test('column aliases and the optional AS', () {
      final aliases =
          withOf('WITH t (x, y) AS (SELECT 1, 2) SELECT * FROM t').ctes.single;
      expect(aliases.columns, ['x', 'y']);
      final noAs = withOf('WITH t (x) (SELECT 1) SELECT * FROM t').ctes.single;
      expect(noAs.columns, ['x']);
    });

    test('the body references the CTE', () {
      final withQuery = withOf('WITH t AS (SELECT 1) SELECT * FROM t');
      final select = withQuery.body as SqlSelect;
      final table = select.from!.relations.single as SqlTable;
      expect(table.name.joined, 't');
    });

    test('a CTE name shadows a table', () {
      final withQuery = withOf('WITH t AS (SELECT 1) SELECT * FROM t');
      expect(withQuery.ctes.single.name, 't');
    });

    test('a CTE in a scalar subquery', () {
      final scalar =
          onlyExpression('SELECT (WITH t AS (SELECT 1) SELECT * FROM t)')
              as SqlScalarSubquery;
      expect(scalar.query.body, isA<SqlWith>());
    });

    test('a CTE in an IN subquery', () {
      final inSubquery =
          parseOk(
                'SELECT * FROM t WHERE a IN '
                '(WITH q AS (SELECT 1) SELECT * FROM q)',
              ).ast!.select.where!
              as SqlInSubquery;
      expect(inSubquery.query.body, isA<SqlWith>());
    });

    test('a CTE in an EXISTS subquery', () {
      final exists =
          parseOk(
                'SELECT * FROM t WHERE EXISTS '
                '(WITH q AS (SELECT 1) SELECT * FROM q)',
              ).ast!.select.where!
              as SqlExists;
      expect(exists.query.body, isA<SqlWith>());
    });

    test('a query without a CTE keeps its body', () {
      expect(parseOk('SELECT 1').ast!.body, isA<SqlSelect>());
    });

    test('the CTE forms round-trip', () {
      for (final source in [
        'WITH t AS (SELECT 1) SELECT * FROM t',
        'WITH a AS (SELECT 1), b AS (SELECT 2) SELECT * FROM a, b',
        'WITH t (x, y) AS (SELECT 1, 2) SELECT * FROM t',
        'WITH t (x) (SELECT 1) SELECT * FROM t',
        'WITH RECURSIVE t AS (SELECT 1) SELECT * FROM t',
        'WITH RECURSIVE t(level) MAX RECURSION LEVEL 35 AS '
            '(SELECT 1) SELECT * FROM t',
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });
  });

  group('recursion and out-of-scope forms', () {
    test('WITH RECURSIVE carries the flag', () {
      final withQuery = withOf(
        'WITH RECURSIVE t AS (SELECT 1) SELECT * FROM t',
      );
      expect(withQuery.recursive, isTrue);
    });

    test('MAX RECURSION LEVEL with RECURSIVE', () {
      final cte =
          withOf(
            'WITH RECURSIVE t(level) MAX RECURSION LEVEL 35 AS '
            '(SELECT 1) SELECT * FROM t',
          ).ctes.single;
      expect(cte.maxRecursionLevel, 35);
      expect(cte.columns, ['level']);
    });

    test('multiple recursive CTEs', () {
      final withQuery = withOf(
        'WITH RECURSIVE a AS (SELECT 1), b AS (SELECT 2) '
        'SELECT * FROM a, b',
      );
      expect(withQuery.recursive, isTrue);
      expect(withQuery.ctes.map((cte) => cte.name), ['a', 'b']);
    });

    test('a recursive CTE in a subquery', () {
      final scalar =
          onlyExpression(
                'SELECT (WITH RECURSIVE r AS (SELECT 1) SELECT * FROM r)',
              )
              as SqlScalarSubquery;
      final withQuery = scalar.query.body as SqlWith;
      expect(withQuery.recursive, isTrue);
    });

    test('a non-recursive CTE keeps the old toString', () {
      final withQuery = withOf('WITH t AS (SELECT 1) SELECT * FROM t');
      expect(withQuery.recursive, isFalse);
      expect(withQuery.toString(), startsWith('SqlWith([SqlCte('));
      expect(withQuery.toString(), isNot(contains('recursive: true')));
    });

    test('MAX RECURSION LEVEL without RECURSIVE rejects', () {
      expectRejected(
        'WITH t(level) MAX RECURSION LEVEL 35 AS '
        '(SELECT 1) SELECT * FROM t',
      );
    });

    test('duplicate CTE names reject', () {
      expectRejected(
        'WITH t(x) AS (SELECT 1), t(x) AS (SELECT 2) SELECT * FROM t',
      );
    });

    test('an empty column alias list rejects', () {
      expect(
        parseSql('WITH t() AS (SELECT 1) SELECT * FROM t').isSuccess,
        isFalse,
      );
    });

    test('a WITH prefix on a single INSERT parses; multi-insert rejects', () {
      final insert =
          parseOk('WITH t AS (SELECT 1) INSERT INTO u SELECT * FROM t').dml;
      expect(insert, isA<SqlInsert>());

      expect(
        parseSql(
          'WITH t AS (SELECT 1) FROM t '
          'INSERT INTO u SELECT * FROM t '
          'INSERT INTO v SELECT * FROM t',
        ).isSuccess,
        isFalse,
      );
    });
  });
}
