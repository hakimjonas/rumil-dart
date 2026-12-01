import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

List<SqlGrouping> groupByOf(String source) =>
    parseOk(source).ast!.select.groupBy;

SqlGroupingSetNode set(List<SqlExpression> expressions) =>
    SqlGroupingSetNode(expressions);

void expectRejected(String source) {
  final result = parseSql(source);
  expect(result, isNot(isA<Success<ParseError, SqlParsed>>()), reason: source);
}

void main() {
  group('plain items and analytics', () {
    test('a plain item is a grouping expression', () {
      final grouping = groupByOf('SELECT a FROM t GROUP BY a').single;
      expect(grouping, isA<SqlGroupingExpression>());
      expect((grouping as SqlGroupingExpression).expression, isA<SqlColumn>());
    });

    test('ROLLUP with expressions and a tuple', () {
      final rollup =
          groupByOf('SELECT a FROM t GROUP BY ROLLUP(a, (b, c))').single
              as SqlRollup;
      expect(rollup.sets, hasLength(2));
      expect(rollup.sets[0].expressions, hasLength(1));
      expect(rollup.sets[1].expressions, hasLength(2));
    });

    test('CUBE with expressions and a tuple', () {
      final cube =
          groupByOf('SELECT a FROM t GROUP BY CUBE(a, (b, c))').single
              as SqlCube;
      expect(cube.sets, hasLength(2));
      expect(cube.sets[1].expressions, hasLength(2));
    });

    test('GROUPING SETS with tuples and the empty set', () {
      final sets =
          groupByOf(
                'SELECT a FROM t GROUP BY GROUPING SETS ((a, b), (c), ())',
              ).single
              as SqlGroupingSets;
      expect(sets.plain, isEmpty);
      expect(sets.elements, hasLength(3));
      expect((sets.elements[2] as SqlGroupingSetNode).expressions, isEmpty);
    });

    test('GROUPING SETS keeps nested analytics', () {
      final sets =
          groupByOf(
                'SELECT a FROM t GROUP BY GROUPING SETS '
                '((a, b), GROUPING SETS (ROLLUP(a, b)))',
              ).single
              as SqlGroupingSets;
      expect(sets.elements.first, isA<SqlGroupingSetNode>());
      final nested = sets.elements.last as SqlGroupingSets;
      expect(nested.elements.single, isA<SqlRollup>());
    });

    test('a mixed list keeps the written order', () {
      final groups = groupByOf('SELECT a FROM t GROUP BY a, CUBE(b), c');
      expect(groups, hasLength(3));
      expect(groups[0], isA<SqlGroupingExpression>());
      expect(groups[1], isA<SqlCube>());
      expect(groups[2], isA<SqlGroupingExpression>());
    });

    test('CUBE and ROLLUP in a group-by position are not calls', () {
      final groups = groupByOf(
        'SELECT a FROM t GROUP BY ROLLUP(a, b), CUBE(a, b)',
      );
      expect(groups[0], isA<SqlRollup>());
      expect(groups[1], isA<SqlCube>());
      for (final grouping in groups) {
        expect(grouping, isNot(isA<SqlFunctionCall>()));
      }
    });

    test('ordinals are ordinary numeric literals', () {
      final cube =
          groupByOf('SELECT a FROM t GROUP BY 1, 2 WITH CUBE').single
              as SqlCube;
      expect(cube.sets, hasLength(2));
      expect(cube.sets[0].expressions.single, isA<SqlNumber>());
      expect(cube.sets[1].expressions.single, isA<SqlNumber>());
    });

    test('GROUPING, GROUPING_ID, and grouping__id are not analytics', () {
      final select =
          parseOk(
            'SELECT GROUPING(a), GROUPING_ID(a, b), grouping__id FROM t '
            'GROUP BY GROUPING(a)',
          ).ast!.select;
      expect(
        (select.items[0] as SqlExpressionItem).expression,
        isA<SqlFunctionCall>(),
      );
      expect(
        (select.items[1] as SqlExpressionItem).expression,
        isA<SqlFunctionCall>(),
      );
      expect(
        (select.items[2] as SqlExpressionItem).expression,
        isA<SqlColumn>(),
      );
      final grouping = select.groupBy.single as SqlGroupingExpression;
      expect(grouping.expression, isA<SqlFunctionCall>());
    });
  });

  group('suffix forms', () {
    test('WITH ROLLUP normalizes to one set per expression', () {
      final rollup =
          groupByOf('SELECT a FROM t GROUP BY a, b WITH ROLLUP').single
              as SqlRollup;
      expect(rollup.sets, hasLength(2));
      expect(rollup.sets[0].expressions, [isA<SqlColumn>()]);
    });

    test('WITH CUBE normalizes to one set per expression', () {
      final cube =
          groupByOf('SELECT a FROM t GROUP BY a, b WITH CUBE').single
              as SqlCube;
      expect(cube.sets, hasLength(2));
    });

    test('a suffix GROUPING SETS keeps the plain list', () {
      final sets =
          groupByOf(
                'SELECT a FROM t GROUP BY a, b GROUPING SETS (c, (a, b))',
              ).single
              as SqlGroupingSets;
      expect(sets.plain, hasLength(2));
      expect((sets.plain[0] as SqlColumn).name.joined, 'a');
      expect((sets.plain[1] as SqlColumn).name.joined, 'b');
      expect(sets.elements, hasLength(2));
    });

    test('an explicit GROUPING SETS item has no plain list', () {
      final groups = groupByOf(
        'SELECT a FROM t GROUP BY a, b, GROUPING SETS (c)',
      );
      expect(groups, hasLength(3));
      expect(groups[0], isA<SqlGroupingExpression>());
      expect(groups[1], isA<SqlGroupingExpression>());
      final sets = groups[2] as SqlGroupingSets;
      expect(sets.plain, isEmpty);
      expect(sets.elements, hasLength(1));
    });

    test('every form round-trips through the green tree', () {
      for (final source in [
        'SELECT a FROM t GROUP BY ROLLUP(a, (b, c))',
        'SELECT a FROM t GROUP BY CUBE(a, (b, c))',
        'SELECT a FROM t GROUP BY GROUPING SETS ((a, b), (c), ())',
        'SELECT a FROM t GROUP BY a, b WITH ROLLUP',
        'SELECT a FROM t GROUP BY a, b WITH CUBE',
        'SELECT a FROM t GROUP BY a, b GROUPING SETS (c, ())',
      ]) {
        final parsed = parseOk(source);
        expect(GreenNodeOps.toSource(parsed.green), source);
      }
    });
  });

  group('aliases', () {
    test('a plain SELECT rejects a grouping alias', () {
      expectRejected('SELECT a FROM t GROUP BY a AS x');
      expectRejected('SELECT a FROM t GROUP BY a x');
      expectRejected('SELECT a FROM t GROUP BY a, b AS y');
    });

    test('a pipe SELECT rejects a grouping alias', () {
      expectRejected('TABLE t |> SELECT a GROUP BY a AS x');
      expectRejected('TABLE t |> SELECT a GROUP BY a x');
    });

    test('a pipe AGGREGATE keeps a grouping alias', () {
      final aggregate =
          parseOk(
                'TABLE t |> AGGREGATE sum(x) GROUP BY a + 1 AS gkey',
              ).ast!.body
              as SqlPipe;
      final op = aggregate.operator as SqlPipeAggregate;
      final grouping = op.groupBy.single as SqlGroupingExpression;
      expect(grouping.alias, 'gkey');
      expect(grouping.expression, isA<SqlBinary>());
    });
  });

  group('pipe SELECT analytics', () {
    test('ROLLUP, CUBE, and GROUPING SETS lower to analytics', () {
      final cube =
          parseOk('TABLE t |> SELECT a, b GROUP BY CUBE(a, b)').ast!.body
              as SqlPipe;
      final cubeOp = cube.operator as SqlPipeSelect;
      expect(cubeOp.groupBy.single, isA<SqlCube>());

      final sets =
          parseOk(
                'TABLE t |> SELECT a GROUP BY GROUPING SETS ((a), ())',
              ).ast!.body
              as SqlPipe;
      final setsOp = sets.operator as SqlPipeSelect;
      expect(setsOp.groupBy.single, isA<SqlGroupingSets>());

      final suffix =
          parseOk('TABLE t |> SELECT a GROUP BY a, b WITH ROLLUP').ast!.body
              as SqlPipe;
      final suffixOp = suffix.operator as SqlPipeSelect;
      expect(suffixOp.groupBy.single, isA<SqlRollup>());
    });
  });

  group('rejections', () {
    test('an empty ROLLUP or CUBE member', () {
      expectRejected('SELECT a FROM t GROUP BY ROLLUP()');
      expectRejected('SELECT a FROM t GROUP BY CUBE()');
      expectRejected('SELECT a FROM t GROUP BY ROLLUP(())');
      expectRejected('SELECT a FROM t GROUP BY CUBE(())');
      expectRejected('SELECT a FROM t GROUP BY GROUPING SETS (ROLLUP(()))');
    });

    test('a suffix after an analytics item', () {
      expectRejected('SELECT a FROM t GROUP BY a, CUBE(b) WITH ROLLUP');
      expectRejected('SELECT a FROM t GROUP BY a, CUBE(b) WITH CUBE');
      expectRejected(
        'SELECT a FROM t GROUP BY a, GROUPING SETS (b) WITH ROLLUP',
      );
      expectRejected(
        'SELECT a FROM t GROUP BY a, b, GROUPING SETS (c) WITH ROLLUP',
      );
      expectRejected(
        'SELECT a FROM t GROUP BY GROUPING SETS ((a)) WITH ROLLUP',
      );
    });

    test('an empty item list', () {
      expectRejected('SELECT a FROM t GROUP BY ()');
      expectRejected('SELECT a FROM t GROUP BY WITH ROLLUP');
      expectRejected('SELECT a FROM t GROUP BY WITH CUBE');
    });

    test('GROUPING SETS needs at least one element', () {
      expectRejected('SELECT a FROM t GROUP BY GROUPING SETS ()');
      expectRejected('SELECT a FROM t GROUP BY a GROUPING SETS ()');
      expectRejected('SELECT a FROM t GROUP BY a, GROUPING SETS ()');
      expectRejected('TABLE t |> SELECT a GROUP BY GROUPING SETS ()');
      expectRejected('TABLE t |> AGGREGATE sum(a) GROUP BY GROUPING SETS ()');
      expect(
        groupByOf('SELECT a FROM t GROUP BY GROUPING SETS (())').single,
        isA<SqlGroupingSets>(),
      );
    });

    test('the 11 Spark-repeat grouping rejections stay rejected', () {
      for (final source in [
        'SELECT course, year, SUM(earnings) FROM courseSales '
            'GROUP BY ROLLUP(course, year, (course, year), ()) '
            'ORDER BY course, year',
        'SELECT course, year, SUM(earnings) FROM courseSales '
            'GROUP BY CUBE(course, year, (course, year), ()) '
            'ORDER BY course, year',
        'SELECT course, year, udaf(earnings) FROM courseSales '
            'GROUP BY ROLLUP(course, year, (course, year), ()) '
            'ORDER BY course, year',
        'SELECT course, year, udaf(earnings) FROM courseSales '
            'GROUP BY CUBE(course, year, (course, year), ()) '
            'ORDER BY course, year',
        'SELECT a, b, c, count(d) FROM grouping GROUP BY WITH ROLLUP',
        'SELECT a, b, c, count(d) FROM grouping GROUP BY WITH CUBE',
        'SELECT a, b, c, udaf(d) FROM grouping GROUP BY WITH ROLLUP',
        'SELECT a, b, c, udaf(d) FROM grouping GROUP BY WITH CUBE',
        'TABLE courseSales |> AGGREGATE sum(earnings) '
            'GROUP BY ROLLUP(course, `year`)',
        'TABLE courseSales |> AGGREGATE sum(earnings) '
            'GROUP BY CUBE(course, `year`)',
        'TABLE courseSales |> AGGREGATE sum(earnings) '
            'GROUP BY course, `year` GROUPING SETS(course, `year`)',
      ]) {
        expectRejected(source);
      }
    });
  });
}
