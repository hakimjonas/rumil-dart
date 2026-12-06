import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:rumil_sql/src/params.dart';
import 'package:rumil_sql/src/query.dart';
import 'package:test/test.dart';

import 'helpers.dart';

bool parsesWith(SqlParserFlags flags, String source) =>
    SqlGrammar(SqlDialect.spark, flags: flags).document.run(source)
        is Success<ParseError, SqlGreen>;

SqlExpression onlyExpressionOf(String source) {
  final select = selectOf(parseOk(source));
  final item = select.items.single;
  expect(item, isA<SqlExpressionItem>(), reason: source);
  return (item as SqlExpressionItem).expression;
}

void main() {
  group('parameter markers', () {
    test('SELECT ? and SELECT :param lower to SqlParameterMarker', () {
      final positional = onlyExpressionOf('SELECT ?');
      expect(positional, isA<SqlParameterMarker>());
      expect(
        (positional as SqlParameterMarker).kind,
        SqlParameterKind.positional,
      );

      final named = onlyExpressionOf('SELECT :param');
      expect(named, isA<SqlParameterMarker>());
      expect((named as SqlParameterMarker).kind, SqlParameterKind.named);
      expect(named.name, 'param');
      expect(named.toString(), 'SqlParameterMarker(named: param)');
    });

    test('a parameter is a constant in a predicate and a LIKE pattern', () {
      final comparison = onlyExpressionOf('SELECT a = ?');
      expect(comparison, isA<SqlBinary>());
      expect((comparison as SqlBinary).right, isA<SqlParameterMarker>());

      final like = onlyExpressionOf('SELECT a LIKE ?');
      expect(like, isA<SqlLike>());
      expect((like as SqlLike).pattern, isA<SqlParameterMarker>());
    });

    test('LIMIT ? uses the ungated constant form', () {
      final query = parseOk('SELECT * FROM t LIMIT ?').ast!;
      expect(query.limit, isA<SqlLimitExpression>());
      expect(
        (query.limit! as SqlLimitExpression).expression,
        isA<SqlParameterMarker>(),
      );
    });

    test('INTO ? BUCKETS carries the parameter', () {
      final parsed = parseOk(
        'CREATE TABLE t (a INT) CLUSTERED BY (a) INTO ? BUCKETS',
      );
      final table = parsed.ddl! as SqlCreateTable;
      expect(table.bucketSpec!.buckets, isNull);
      expect(table.bucketSpec!.bucketsParameter, isA<SqlParameterMarker>());
      expect(
        table.bucketSpec!.toString(),
        'SqlBucketSpec([a], sortedBy: [], buckets: '
        'SqlParameterMarker(positional))',
      );
    });

    test('TABLESAMPLE BUCKET ? OUT OF ? carries both markers', () {
      final relation = relationOf(
        'SELECT * FROM t TABLESAMPLE (BUCKET ? OUT OF ?)',
      );
      expect(relation, isA<SqlSampledRelation>());
      final sample = (relation as SqlSampledRelation).sample;
      final bucket = sample.method as SqlSampleBucket;
      expect(bucket.numerator, isNull);
      expect(bucket.denominator, isNull);
      expect(bucket.numeratorParameter, isA<SqlParameterMarker>());
      expect(bucket.denominatorParameter, isA<SqlParameterMarker>());
      expect(
        bucket.toString(),
        'SqlSampleBucket(SqlParameterMarker(positional) OUT OF '
        'SqlParameterMarker(positional))',
      );
    });

    test('TABLESAMPLE REPEATABLE (?) carries the seed marker', () {
      final relation = relationOf(
        'SELECT * FROM t TABLESAMPLE (1 ROWS) REPEATABLE (?)',
      );
      final sample = (relation as SqlSampledRelation).sample;
      expect(sample.seed, isNull);
      expect(sample.seedParameter, isA<SqlParameterMarker>());
    });

    test('VERSION AS OF ? and :v carry a parameter version', () {
      for (final source in [
        'SELECT * FROM t VERSION AS OF ?',
        'SELECT * FROM t VERSION AS OF :v',
      ]) {
        final table = tableOf(source);
        final version = table.temporal!.version!;
        expect(version.value, '');
        expect(version.integer, isFalse);
        expect(version.parameter, isA<SqlParameterMarker>(), reason: source);
      }
    });

    test('a property value carries the marker', () {
      final table = tableOf('SELECT * FROM t WITH (k = ?)');
      final property = table.options!.properties.single;
      expect(property.valueParameter, isA<SqlParameterMarker>());
      expect(property.value, isNull);
    });

    test('typed and interval literals carry the marker', () {
      final typed = onlyExpressionOf('SELECT DATE ?');
      expect(typed, isA<SqlTypedLiteral>());
      expect((typed as SqlTypedLiteral).parameter, isA<SqlParameterMarker>());

      final interval = onlyExpressionOf('SELECT INTERVAL ? DAY');
      expect(interval, isA<SqlIntervalMulti>());
      final part = (interval as SqlIntervalMulti).parts.single;
      expect(part.valueParameter, isA<SqlParameterMarker>());
      expect(part.value, '');
    });

    test('the gated positions reject when substitution is off', () {
      const off = SqlParserFlags(parameterSubstitutionEnabled: false);
      for (final source in [
        'SELECT * FROM t VERSION AS OF ?',
        'CREATE TABLE t (a INT) CLUSTERED BY (a) INTO ? BUCKETS',
        'SELECT * FROM t TABLESAMPLE (BUCKET ? OUT OF ?)',
        'SELECT * FROM t WITH (k = ?)',
        'SELECT DATE ?',
        'SELECT INTERVAL ? DAY',
      ]) {
        expect(parsesWith(off, source), isFalse, reason: source);
      }
    });

    test('the constant forms stay accepted when substitution is off', () {
      const off = SqlParserFlags(parameterSubstitutionEnabled: false);
      for (final source in [
        'SELECT ?',
        'SELECT :param',
        'SELECT a = ?',
        'SELECT a LIKE ?',
        'SELECT * FROM t LIMIT ?',
      ]) {
        expect(parsesWith(off, source), isTrue, reason: source);
      }
    });
  });
}

SqlRelation relationOf(String source) {
  final select = selectOf(parseOk(source));
  return select.from!.relations.single;
}

SqlTable tableOf(String source) {
  final relation = relationOf(source);
  expect(relation, isA<SqlTable>(), reason: source);
  return relation as SqlTable;
}
