import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlFunctionCall callOf(String source) =>
    onlyExpression(source) as SqlFunctionCall;

SqlWindowDefinition definitionOf(String source) =>
    callOf(source).window! as SqlWindowDefinition;

void expectRejected(String source) {
  final result = parseSql(source);
  expect(result, isNot(isA<Success<ParseError, SqlParsed>>()), reason: source);
  final errors = switch (result) {
    Failure(:final errorThunk) => errorThunk(),
    Partial(:final errorThunk) => errorThunk(),
    _ => const <ParseError>[],
  };
  expect(errors, isNotEmpty, reason: source);
  expect(
    errors.any((error) => error.location.offset > 0),
    isTrue,
    reason: 'the rejection must be located: $source',
  );
}

void main() {
  group('frames', () {
    test('single bound keeps end null', () {
      final frame =
          definitionOf('SELECT sum(x) OVER (ROWS 1 PRECEDING)').frame!;
      expect(frame.kind, SqlFrameKind.rows);
      expect(frame.start, isA<SqlPreceding>());
      expect(frame.end, isNull);
    });

    test('BETWEEN with both bounds', () {
      final frame =
          definitionOf(
            'SELECT sum(x) OVER '
            '(ROWS BETWEEN 1 PRECEDING AND 1 FOLLOWING)',
          ).frame!;
      expect(frame.start, isA<SqlPreceding>());
      expect(frame.end, isA<SqlFollowing>());
    });

    test('RANGE and unbounded bounds', () {
      final frame =
          definitionOf(
            'SELECT sum(x) OVER '
            '(RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)',
          ).frame!;
      expect(frame.kind, SqlFrameKind.range);
      expect(frame.start, isA<SqlUnboundedPreceding>());
      expect(frame.end, isA<SqlCurrentRow>());

      final following =
          definitionOf(
            'SELECT sum(x) OVER '
            '(ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING)',
          ).frame!;
      expect(following.end, isA<SqlUnboundedFollowing>());
    });

    test('literal bounds: decimal, string, interval, cast, arithmetic', () {
      final decimal =
          definitionOf('SELECT sum(x) OVER (ROWS 2.5 PRECEDING)').frame!;
      expect(decimal.start, isA<SqlPreceding>());

      final string =
          definitionOf("SELECT sum(x) OVER (ROWS '1' PRECEDING)").frame!;
      expect(string.start, isA<SqlPreceding>());

      final interval =
          definitionOf(
            "SELECT sum(x) OVER (ROWS INTERVAL '1' DAY PRECEDING)",
          ).frame!;
      expect(interval.start, isA<SqlPreceding>());

      final cast =
          definitionOf(
            'SELECT sum(x) OVER (ROWS CAST(1 AS INT) PRECEDING)',
          ).frame!;
      expect(cast.start, isA<SqlPreceding>());

      final arithmetic =
          definitionOf('SELECT sum(x) OVER (ROWS 1 + 2 PRECEDING)').frame!;
      expect(arithmetic.start, isA<SqlPreceding>());
    });

    test('non-literal bounds reject', () {
      expectRejected('SELECT sum(x) OVER (ROWS current_date PRECEDING)');
      expectRejected('SELECT sum(x) OVER (ROWS a PRECEDING)');
      expectRejected('SELECT sum(x) OVER (ROWS f(1) PRECEDING)');
      expectRejected('SELECT sum(x) OVER (ROWS (SELECT 1) PRECEDING)');
    });
  });

  group('window definitions', () {
    test('partition and order synonyms', () {
      final partition = definitionOf(
        'SELECT sum(x) OVER (DISTRIBUTE BY a ORDER BY b)',
      );
      expect(partition.partitionBy, hasLength(1));
      expect(partition.orderBy, hasLength(1));

      final sort = definitionOf(
        'SELECT sum(x) OVER (PARTITION BY a SORT BY b)',
      );
      expect(sort.partitionBy, hasLength(1));
      expect(sort.orderBy, hasLength(1));
    });

    test('CLUSTER BY fills partition and leaves order empty', () {
      final definition = definitionOf('SELECT sum(x) OVER (CLUSTER BY a, b)');
      expect(definition.partitionBy, hasLength(2));
      expect(definition.orderBy, isEmpty);
    });

    test('empty definition is accepted', () {
      final definition = definitionOf('SELECT sum(x) OVER ()');
      expect(definition.partitionBy, isEmpty);
      expect(definition.orderBy, isEmpty);
      expect(definition.frame, isNull);
    });

    test('round-trip keeps the written synonyms and frame', () {
      for (final source in [
        'SELECT sum(x) OVER (DISTRIBUTE BY a SORT BY b DESC NULLS LAST)',
        'SELECT sum(x) OVER (CLUSTER BY a, b)',
        'SELECT sum(x) OVER (ROWS BETWEEN 1 PRECEDING AND CURRENT ROW)',
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });
  });

  group('references and named windows', () {
    test('OVER name, OVER (name), and OVER IDENTIFIER', () {
      expect(callOf('SELECT sum(x) OVER w').window, isA<SqlWindowReference>());
      expect(
        callOf('SELECT sum(x) OVER (w)').window,
        isA<SqlWindowReference>(),
      );
      final literal = callOf("SELECT sum(x) OVER IDENTIFIER('w')").window;
      expect((literal! as SqlWindowReference).name, 'w');
    });

    test('WINDOW clause in SELECT and pipe SELECT', () {
      final select =
          parseOk(
            'SELECT sum(x) OVER w FROM t '
            'WINDOW w AS (PARTITION BY a ORDER BY b)',
          ).ast!.select;
      expect(select.windows, hasLength(1));
      expect(select.windows.single.name, 'w');
      expect(select.windows.single.spec, isA<SqlWindowDefinition>());

      final pipe =
          parseOk(
                'TABLE t |> SELECT sum(x) OVER w WINDOW w AS (PARTITION BY a)',
              ).ast!.body
              as SqlPipe;
      final op = pipe.operator as SqlPipeSelect;
      expect(op.windows, hasLength(1));
      expect(op.toString(), contains('windows: [SqlNamedWindow(w,'));
    });

    test('forward references are allowed', () {
      final select =
          parseOk(
            'SELECT sum(x) OVER w2 FROM t '
            'WINDOW w2 AS w1, w1 AS (PARTITION BY a)',
          ).ast!.select;
      expect(select.windows, hasLength(2));
      expect(select.windows[0].spec, isA<SqlWindowReference>());
      expect(select.windows[1].spec, isA<SqlWindowDefinition>());
    });

    test('OVER to an undefined name is accepted', () {
      expect(
        parseOk('SELECT sum(x) OVER missing FROM t').ast!.select.items,
        hasLength(1),
      );
    });

    test('duplicate, undefined, and chained references reject', () {
      expectRejected(
        'SELECT sum(x) OVER w FROM t WINDOW w AS (PARTITION BY a), '
        'w AS (PARTITION BY b)',
      );
      expectRejected('SELECT sum(x) OVER w FROM t WINDOW w AS missing');
      expectRejected(
        'SELECT sum(x) OVER w FROM t '
        'WINDOW w AS w1, w1 AS w2, w2 AS (PARTITION BY a)',
      );
    });

    test('identifier-lite names are single-part and decoded', () {
      expectRejected("SELECT sum(x) OVER IDENTIFIER('a.b') FROM t");
      final dotted =
          callOf("SELECT sum(x) OVER IDENTIFIER('`a.b`')").window
              as SqlWindowReference;
      expect(dotted.name, 'a.b');

      final named =
          parseOk(
            "SELECT sum(x) OVER IDENTIFIER('w') FROM t "
            "WINDOW IDENTIFIER('w') AS (PARTITION BY a)",
          ).ast!.select;
      expect(named.windows.single.name, 'w');
    });
  });

  group('increment-10 residues', () {
    test('WITHIN GROUP with frame and named window', () {
      expect(
        parseOk(
          'SELECT mode() WITHIN GROUP (ORDER BY x) '
          'OVER (PARTITION BY a ROWS BETWEEN 1 PRECEDING AND CURRENT ROW) '
          'FROM t',
        ).ast!.select.items,
        hasLength(1),
      );
      expect(
        parseOk(
          'SELECT mode() WITHIN GROUP (ORDER BY x) OVER w FROM t '
          'WINDOW w AS (PARTITION BY a)',
        ).ast!.select.windows,
        hasLength(1),
      );
    });

    test('FILTER with a frame', () {
      expect(
        parseOk(
          'SELECT sum(x) FILTER (WHERE y) OVER '
          '(PARTITION BY a ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) '
          'FROM t',
        ).ast!.select.items,
        hasLength(1),
      );
    });

    test('window ORDER BY NULLS in a frame', () {
      final frame = definitionOf(
        'SELECT sum(x) OVER '
        '(ORDER BY a DESC NULLS FIRST ROWS 1 PRECEDING)',
      );
      expect(frame.orderBy.single.nulls, SqlNullsOrdering.first);
      expect(frame.frame, isNotNull);
    });
  });

  group('correction B', () {
    test('IDENTIFIER WITHIN GROUP is not identifier-lite', () {
      expectRejected("SELECT IDENTIFIER('a b') WITHIN GROUP (ORDER BY x)");
    });
  });
}
