import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlRelation relationOf(String source) =>
    parseOk(source).ast!.select.from!.relations.single;

SqlPipeOperator pipeOperatorOf(String source) =>
    (parseOk(source).ast!.body as SqlPipe).operator;

void main() {
  group('pivot', () {
    test('scalar values and one aggregate', () {
      final relation = relationOf(
        'SELECT * FROM t PIVOT (sum(a) FOR b IN (1, 2))',
      );
      expect(relation, isA<SqlPivotRelation>());
      final pivot = (relation as SqlPivotRelation).pivot;
      expect(relation.base, isA<SqlTable>());
      expect(pivot.aggregates, hasLength(1));
      expect(
        (pivot.aggregates.single as SqlExpressionItem).expression,
        isA<SqlFunctionCall>(),
      );
      expect(pivot.forColumns.map((name) => name.joined), ['b']);
      expect(pivot.values.map((value) => value.expression), [
        isA<SqlNumber>(),
        isA<SqlNumber>(),
      ]);
      expect(pivot.alias, isNull);
    });

    test('multiple aggregates with aliases', () {
      final pivot =
          (relationOf(
                    'SELECT * FROM t PIVOT (sum(a) s, avg(a) v FOR b IN (1, 2))',
                  )
                  as SqlPivotRelation)
              .pivot;
      expect(pivot.aggregates, hasLength(2));
      expect((pivot.aggregates[0] as SqlExpressionItem).alias, 's');
      expect((pivot.aggregates[1] as SqlExpressionItem).alias, 'v');
    });

    test('tuple for columns and tuple values', () {
      final pivot =
          (relationOf(
                    'SELECT * FROM t PIVOT (sum(a) FOR (b, c) IN ((1, 2), (3, 4)))',
                  )
                  as SqlPivotRelation)
              .pivot;
      expect(pivot.forColumns.map((name) => name.joined), ['b', 'c']);
      expect(pivot.values, hasLength(2));
      expect(pivot.values[0].expression, isA<SqlRowConstructor>());
    });

    test('value aliases', () {
      final pivot =
          (relationOf('SELECT * FROM t PIVOT (sum(a) FOR b IN (1 AS x, 2 y))')
                  as SqlPivotRelation)
              .pivot;
      expect(pivot.values[0].alias, 'x');
      expect(pivot.values[1].alias, 'y');
    });

    test('clause alias, with and without AS', () {
      for (final source in [
        'SELECT * FROM t PIVOT (sum(a) FOR b IN (1, 2)) pv',
        'SELECT * FROM t PIVOT (sum(a) FOR b IN (1, 2)) AS pv',
      ]) {
        final pivot = (relationOf(source) as SqlPivotRelation).pivot;
        expect(pivot.alias, 'pv', reason: source);
      }
    });

    test('identifier-lite clause alias', () {
      final pivot =
          (relationOf(
                    "SELECT * FROM t PIVOT (sum(a) FOR b IN (1, 2)) IDENTIFIER('pv')",
                  )
                  as SqlPivotRelation)
              .pivot;
      expect(pivot.alias, 'pv');
    });

    test('subquery base', () {
      final relation = relationOf(
        'SELECT * FROM (SELECT 1) PIVOT (sum(a) FOR b IN (1, 2))',
      );
      expect((relation as SqlPivotRelation).base, isA<SqlSubquery>());
    });

    test('pivot over a join result', () {
      final relation = relationOf(
        'SELECT * FROM t1 JOIN t2 ON t1.a = t2.a PIVOT (sum(a) FOR b IN (1))',
      );
      expect((relation as SqlPivotRelation).base, isA<SqlJoin>());
    });

    test('join over a pivoted relation', () {
      final relation = relationOf(
        'SELECT * FROM t PIVOT (sum(a) FOR b IN (1)) JOIN u ON t.a = u.a',
      );
      final join = relation as SqlJoin;
      expect(join.left, isA<SqlPivotRelation>());
      expect(join.right, isA<SqlTable>());
    });

    test('a comma-separated relation pivots only its own relation', () {
      final relations =
          parseOk(
            'SELECT * FROM a, b PIVOT (sum(x) FOR y IN (1))',
          ).ast!.select.from!.relations;
      expect(relations, hasLength(2));
      expect(relations[0], isA<SqlTable>());
      expect(relations[1], isA<SqlPivotRelation>());
      expect((relations[1] as SqlPivotRelation).base, isA<SqlTable>());
    });

    test('pivot is non-reserved: a bare pivot is a table alias', () {
      final relation = relationOf('SELECT * FROM t pivot');
      expect(relation, isA<SqlTable>());
      expect((relation as SqlTable).alias?.name, 'pivot');
    });

    test('pipe pivot', () {
      final operator = pipeOperatorOf(
        'table t |> pivot (sum(a) for b in (1, 2))',
      );
      expect(operator, isA<SqlPipePivot>());
      expect((operator as SqlPipePivot).pivot.forColumns.single.joined, 'b');
    });

    test('round-trips', () {
      const source =
          'SELECT * FROM t PIVOT (sum(a) s, avg(a) v '
          'FOR (b, c) IN ((1, 2) AS x, (3, 4))) AS pv';
      expect(GreenNodeOps.toSource(parseOk(source).green), source);
    });
  });

  group('unpivot', () {
    test('single value', () {
      final relation = relationOf(
        'SELECT * FROM t UNPIVOT (val FOR col IN (a, b))',
      );
      expect(relation, isA<SqlUnpivotRelation>());
      final unpivot = (relation as SqlUnpivotRelation).unpivot;
      expect(unpivot.includeNulls, isNull);
      expect(unpivot.valueColumns.map((name) => name.joined), ['val']);
      expect(unpivot.nameColumn, 'col');
      expect(unpivot.columns, hasLength(2));
      expect(unpivot.columns[0].columns.single.joined, 'a');
      expect(unpivot.columns[1].columns.single.joined, 'b');
      expect(unpivot.alias, isNull);
    });

    test('single value with column aliases', () {
      final unpivot =
          (relationOf('SELECT * FROM t UNPIVOT (val FOR col IN (a AS A, b B))')
                  as SqlUnpivotRelation)
              .unpivot;
      expect(unpivot.columns[0].alias, 'A');
      expect(unpivot.columns[1].alias, 'B');
    });

    test('multiple values with column-set aliases', () {
      final unpivot =
          (relationOf(
                    'SELECT * FROM t UNPIVOT '
                    '((v1, v2) FOR col IN ((a, b) AS first, (c, d) second))',
                  )
                  as SqlUnpivotRelation)
              .unpivot;
      expect(unpivot.valueColumns.map((name) => name.joined), ['v1', 'v2']);
      expect(unpivot.columns, hasLength(2));
      expect(unpivot.columns[0].columns.map((name) => name.joined), ['a', 'b']);
      expect(unpivot.columns[0].alias, 'first');
      expect(unpivot.columns[1].alias, 'second');
    });

    test('INCLUDE NULLS and EXCLUDE NULLS', () {
      final included =
          (relationOf(
                    'SELECT * FROM t UNPIVOT INCLUDE NULLS '
                    '(val FOR col IN (a, b))',
                  )
                  as SqlUnpivotRelation)
              .unpivot;
      expect(included.includeNulls, isTrue);
      final excluded =
          (relationOf(
                    'SELECT * FROM t UNPIVOT EXCLUDE NULLS '
                    '(val FOR col IN (a, b))',
                  )
                  as SqlUnpivotRelation)
              .unpivot;
      expect(excluded.includeNulls, isFalse);
    });

    test('clause alias, with and without AS', () {
      for (final source in [
        'SELECT * FROM t UNPIVOT (val FOR col IN (a, b)) up',
        'SELECT * FROM t UNPIVOT (val FOR col IN (a, b)) AS up',
      ]) {
        final unpivot = (relationOf(source) as SqlUnpivotRelation).unpivot;
        expect(unpivot.alias, 'up', reason: source);
      }
    });

    test('identifier-lite column aliases', () {
      final unpivot =
          (relationOf(
                    'SELECT * FROM t UNPIVOT (val FOR col IN '
                    "(a AS IDENTIFIER('col_a'), b AS IDENTIFIER('col_b')))",
                  )
                  as SqlUnpivotRelation)
              .unpivot;
      expect(unpivot.columns[0].alias, 'col_a');
      expect(unpivot.columns[1].alias, 'col_b');
    });

    test('identifier-lite column-set aliases', () {
      final unpivot =
          (relationOf(
                    'SELECT * FROM t UNPIVOT ((v1, v2) FOR col IN '
                    "((a, b) AS IDENTIFIER('cols_ab'), "
                    "(b, c) AS IDENTIFIER('cols_bc')))",
                  )
                  as SqlUnpivotRelation)
              .unpivot;
      expect(unpivot.columns[0].alias, 'cols_ab');
      expect(unpivot.columns[1].alias, 'cols_bc');
    });

    test('identifier-lite value and name columns', () {
      final unpivot =
          (relationOf(
                    'SELECT * FROM t UNPIVOT '
                    "(IDENTIFIER('val') FOR IDENTIFIER('col') IN (a, b))",
                  )
                  as SqlUnpivotRelation)
              .unpivot;
      expect(unpivot.valueColumns.single.joined, 'val');
      expect(unpivot.nameColumn, 'col');
    });

    test('multipart unpivoted columns', () {
      final unpivot =
          (relationOf('SELECT * FROM t UNPIVOT (val FOR col IN (t.a, u.b))')
                  as SqlUnpivotRelation)
              .unpivot;
      expect(unpivot.columns[0].columns.single.joined, 't.a');
      expect(unpivot.columns[1].columns.single.joined, 'u.b');
    });

    test('pipe unpivot, with and without INCLUDE NULLS', () {
      final plain = pipeOperatorOf(
        'table t |> unpivot (val for col in (a, b))',
      );
      expect(plain, isA<SqlPipeUnpivot>());
      expect((plain as SqlPipeUnpivot).unpivot.includeNulls, isNull);
      final included = pipeOperatorOf(
        'table t |> unpivot include nulls (val for col in (a, b))',
      );
      expect((included as SqlPipeUnpivot).unpivot.includeNulls, isTrue);
    });

    test('a relation allows pivot and unpivot in sequence', () {
      final relation = relationOf(
        'SELECT * FROM t PIVOT (sum(a) FOR b IN (1)) '
        'UNPIVOT INCLUDE NULLS (v FOR c IN (a, b))',
      );
      expect(relation, isA<SqlUnpivotRelation>());
      expect((relation as SqlUnpivotRelation).base, isA<SqlPivotRelation>());
    });

    test('round-trips', () {
      const source =
          'SELECT * FROM t UNPIVOT INCLUDE NULLS '
          '((v1, v2) FOR col IN ((a, b) AS first, (c, d))) up';
      expect(GreenNodeOps.toSource(parseOk(source).green), source);
    });
  });

  group('rejections', () {
    test('empty pivot aggregate list', () {
      expectRejected('SELECT * FROM t PIVOT ()');
    });

    test('empty FOR column list', () {
      expectRejected('SELECT * FROM t PIVOT (sum(a) FOR () IN (1))');
    });

    test('empty pivot value list', () {
      expectRejected('SELECT * FROM t PIVOT (sum(a) FOR b IN ())');
    });

    test('missing FOR or IN', () {
      expectRejected('SELECT * FROM t PIVOT (sum(a) b IN (1))');
      expectRejected('SELECT * FROM t PIVOT (sum(a) FOR b (1))');
    });

    test('empty unpivot column list', () {
      expectRejected('SELECT * FROM t UNPIVOT (val FOR col IN ())');
    });

    test('empty unpivot value names', () {
      expectRejected('SELECT * FROM t UNPIVOT (() FOR col IN ((a, b)))');
    });

    test('empty unpivot column set', () {
      expectRejected('SELECT * FROM t UNPIVOT ((v1, v2) FOR col IN (()))');
    });

    test('the pipe rejects pivot followed by unpivot', () {
      expectRejected(
        'table t |> pivot (sum(a) for b in (1)) unpivot (v for c in (a, b))',
      );
    });

    test('the pipe rejects unpivot followed by pivot', () {
      expectRejected(
        'table t |> unpivot (v for c in (a, b)) pivot (sum(a) for b in (1))',
      );
    });

    test('the pipe rejects two pivot clauses', () {
      expectRejected(
        'table t |> pivot (sum(a) for b in (1)) pivot (sum(a) for b in (1))',
      );
    });
  });
}
