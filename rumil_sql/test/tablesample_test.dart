import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlSample onlySample(String source) {
  final select = selectOf(parseOk(source));
  final relation = select.from!.relations.single;
  expect(relation, isA<SqlSampledRelation>());
  return (relation as SqlSampledRelation).sample;
}

SqlPipeSample onlyPipeSample(String source) {
  final body = parseOk(source).ast!.body;
  expect(body, isA<SqlPipe>());
  final operator = (body as SqlPipe).operator;
  expect(operator, isA<SqlPipeSample>());
  return operator as SqlPipeSample;
}

void main() {
  group('sample methods', () {
    test('percent and repeatable seed', () {
      final sample = onlySample(
        'SELECT * FROM t TABLESAMPLE (100 PERCENT) REPEATABLE (7)',
      );
      expect(sample.type, isNull);
      final method = sample.method as SqlSamplePercent;
      expect(method.percent, 100.0);
      expect(method.decimal, isFalse);
      expect(sample.seed, 7);
    });

    test('a decimal percent keeps the decimal flag', () {
      final sample = onlySample('SELECT * FROM t TABLESAMPLE (0.5 PERCENT)');
      final method = sample.method as SqlSamplePercent;
      expect(method.percent, 0.5);
      expect(method.decimal, isTrue);
    });

    test('SYSTEM and BERNOULLI are carried', () {
      expect(
        onlySample('SELECT * FROM t TABLESAMPLE SYSTEM (1 PERCENT)').type,
        SqlSampleType.system,
      );
      expect(
        onlySample('SELECT * FROM t TABLESAMPLE BERNOULLI (1 PERCENT)').type,
        SqlSampleType.bernoulli,
      );
    });

    test('a negative ROWS expression is kept', () {
      final sample = onlySample('SELECT * FROM t TABLESAMPLE (-1 ROWS)');
      final method = sample.method as SqlSampleRows;
      expect(method.rows, isA<SqlUnary>());
      expect((method.rows as SqlUnary).operator, '-');
      expect(sample.seed, isNull);
    });

    test('BUCKET with a denominator', () {
      final sample = onlySample(
        'SELECT * FROM t TABLESAMPLE (BUCKET 1 OUT OF 4)',
      );
      final method = sample.method as SqlSampleBucket;
      expect(method.numerator, 1);
      expect(method.denominator, 4);
      expect(method.on, isNull);
    });

    test('a sample keeps the table alias', () {
      final select = selectOf(
        parseOk('SELECT * FROM t TABLESAMPLE (100 PERCENT) REPEATABLE (0) x'),
      );
      final relation = select.from!.relations.single as SqlSampledRelation;
      expect(relation.alias?.name, 'x');
      expect(relation.sample.seed, 0);
    });

    test('a subquery and a parenthesised relation can be sampled', () {
      expect(
        selectOf(
          parseOk('SELECT * FROM (SELECT 1) TABLESAMPLE (10 PERCENT) s'),
        ).from!.relations.single,
        isA<SqlSampledRelation>(),
      );
      expect(
        selectOf(
          parseOk('SELECT * FROM (t) TABLESAMPLE (10 PERCENT) s'),
        ).from!.relations.single,
        isA<SqlSampledRelation>(),
      );
    });
  });

  group('pipe samples', () {
    test('percent, rows, and bucket right sides', () {
      final percent = onlyPipeSample(
        'table t |> tablesample (100 percent) repeatable (0)',
      );
      expect((percent.sample.method as SqlSamplePercent).percent, 100.0);
      expect(percent.sample.seed, 0);
      final rows = onlyPipeSample('table t |> tablesample (2 rows)');
      expect((rows.sample.method as SqlSampleRows).rows, isA<SqlNumber>());
      final bucket = onlyPipeSample(
        'table t |> tablesample (bucket 1 out of 1)',
      );
      expect((bucket.sample.method as SqlSampleBucket).denominator, 1);
    });

    test('chained samples stay left to right', () {
      final body =
          parseOk(
                'table t '
                '|> tablesample (100 percent) repeatable (0) '
                '|> tablesample (5 rows) repeatable (0) '
                '|> tablesample (bucket 1 out of 1) repeatable (0)',
              ).ast!.body
              as SqlPipe;
      final outer = body.operator as SqlPipeSample;
      final middle = (body.input as SqlPipe).operator as SqlPipeSample;
      final inner =
          ((body.input as SqlPipe).input as SqlPipe).operator as SqlPipeSample;
      expect((inner.sample.method as SqlSamplePercent).percent, 100.0);
      expect((middle.sample.method as SqlSampleRows).rows, isA<SqlNumber>());
      expect((outer.sample.method as SqlSampleBucket).numerator, 1);
    });

    test('a sample on a pipe join right relation', () {
      final body =
          parseOk(
                'table join_test_t1 '
                '|> inner join join_test_t2 '
                'tablesample (100 percent) repeatable (0) jt2 using (a)',
              ).ast!.body
              as SqlPipe;
      final join = body.operator as SqlPipeJoin;
      expect(join.right, isA<SqlSampledRelation>());
      expect((join.right as SqlSampledRelation).sample.seed, 0);
    });

    test('negative and attribute-bearing ROWS right sides', () {
      final negative = onlyPipeSample('table t |> tablesample (-5 rows)');
      expect((negative.sample.method as SqlSampleRows).rows, isA<SqlUnary>());
      final attribute = onlyPipeSample('table t |> tablesample (x rows)');
      expect((attribute.sample.method as SqlSampleRows).rows, isA<SqlColumn>());
    });
  });

  group('the eight corpus statements', () {
    const statements = <String>[
      'SELECT * FROM testData TABLESAMPLE (-1 ROWS)',
      'table t |> tablesample (100 percent) repeatable (0)',
      'table t |> tablesample (2 rows) repeatable (0)',
      'table t |> tablesample (bucket 1 out of 1) repeatable (0)',
      'table t '
          '|> tablesample (100 percent) repeatable (0) '
          '|> tablesample (5 rows) repeatable (0) '
          '|> tablesample (bucket 1 out of 1) repeatable (0)',
      'table t |> tablesample (-5 rows)',
      'table t |> tablesample (x rows)',
      'table join_test_t1 '
          '|> inner join join_test_t2 '
          'tablesample (100 percent) repeatable (0) jt2 using (a)',
    ];
    for (final sql in statements) {
      test(sql, () {
        parseOk(sql);
      });
    }
  });

  group('rejections', () {
    test('the sampling method is required', () {
      expectRejected('SELECT * FROM t TABLESAMPLE ()');
    });

    test('SYSTEM does not accept REPEATABLE', () {
      expectRejected(
        'SELECT * FROM t TABLESAMPLE SYSTEM (1 PERCENT) REPEATABLE (0)',
      );
    });

    test('SYSTEM does not accept ROWS, BUCKET, or bytes', () {
      expectRejected('SELECT * FROM t TABLESAMPLE SYSTEM (1 ROWS)');
      expectRejected('SELECT * FROM t TABLESAMPLE SYSTEM (BUCKET 1 OUT OF 2)');
      expectRejected('SELECT * FROM t TABLESAMPLE SYSTEM (200)');
    });

    test('a percentage outside [0, 100] is rejected', () {
      expectRejected('SELECT * FROM t TABLESAMPLE (-1 PERCENT)');
      expectRejected('SELECT * FROM t TABLESAMPLE (101 PERCENT)');
    });

    test('an invalid bucket is rejected', () {
      expectRejected('SELECT * FROM t TABLESAMPLE (BUCKET 2 OUT OF 1)');
      expectRejected('SELECT * FROM t TABLESAMPLE (BUCKET 1 OUT OF 0)');
    });

    test('a bucket ON target is rejected', () {
      expectRejected('SELECT * FROM t TABLESAMPLE (BUCKET 1 OUT OF 2 ON c)');
      expectRejected('SELECT * FROM t TABLESAMPLE (BUCKET 1 OUT OF 2 ON f())');
    });

    test('byte-length methods are rejected', () {
      expectRejected('SELECT * FROM t TABLESAMPLE (200)');
      expectRejected('SELECT * FROM t TABLESAMPLE (200b)');
    });
  });

  group('relations without a sample are unchanged', () {
    test('a table is still a SqlTable', () {
      final select = selectOf(parseOk('SELECT * FROM t'));
      expect(select.from!.relations.single, isA<SqlTable>());
    });

    test('a pipe select is still a SqlPipeSelect', () {
      final body = parseOk('table t |> select x').ast!.body;
      expect((body as SqlPipe).operator, isA<SqlPipeSelect>());
    });

    test('a tablesample alias without parentheses stays an alias', () {
      final select = selectOf(parseOk('SELECT * FROM t TABLESAMPLE'));
      expect(select.from!.relations.single, isA<SqlTable>());
      expect(select.from!.relations.single.alias?.name, 'TABLESAMPLE');
    });
  });
}
