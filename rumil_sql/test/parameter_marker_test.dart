import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

bool parsesWith(SqlParserFlags flags, String source) =>
    parseSql(source, flags: flags) is Success<ParseError, SqlParsed>;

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

    test('constant string literals mix strings and markers', () {
      final after = onlyExpressionOf("SELECT 'a' ?");
      expect(after, isA<SqlStringLit>());
      expect((after as SqlStringLit).parts, hasLength(2));
      expect(after.parts[0], isA<SqlString>());
      expect(after.parts[1], isA<SqlParameterMarker>());
      expect(
        after.toString(),
        'SqlStringLit([SqlString(a), SqlParameterMarker(positional)])',
      );

      final before = onlyExpressionOf("SELECT ? 'a'");
      expect(before, isA<SqlStringLit>());
      expect((before as SqlStringLit).parts[0], isA<SqlParameterMarker>());
      expect(before.parts[1], isA<SqlString>());
    });

    test('adjacent interval strings coalesce', () {
      final interval = onlyExpressionOf("SELECT INTERVAL '1' '2' DAY");
      expect(interval, isA<SqlIntervalMulti>());
      final part = (interval as SqlIntervalMulti).parts.single;
      expect(part.value, "'1''2'");
      expect(part.valueParameter, isNull);
    });

    test('interval and property values carry their markers', () {
      final interval = onlyExpressionOf('SELECT INTERVAL ? DAY');
      expect(interval, isA<SqlIntervalMulti>());
      expect(
        (interval as SqlIntervalMulti).parts.single.valueParameter,
        isA<SqlParameterMarker>(),
      );

      final table = tableOf('SELECT * FROM t WITH (k = ?)');
      expect(
        table.options!.properties.single.valueParameter,
        isA<SqlParameterMarker>(),
      );
    });

    test('adjacent property strings coalesce', () {
      final table = tableOf("SELECT * FROM t WITH (k = 'a' 'b')");
      final property = table.options!.properties.single;
      expect(property.value, 'ab');
      expect(property.valueParameter, isNull);
    });

    test('typed literals reject a parameter value', () {
      for (final source in [
        'SELECT DATE ?',
        'SELECT TIMESTAMP ?',
        'SELECT DECIMAL ?',
      ]) {
        expect(
          parsesWith(const SqlParserFlags(), source),
          isFalse,
          reason: source,
        );
      }
      expect(
        parsesWith(const SqlParserFlags(), "SELECT DATE '2020-01-01'"),
        isTrue,
      );
    });

    test('the gated positions reject when substitution is off', () {
      const off = SqlParserFlags(parameterSubstitutionEnabled: false);
      for (final source in [
        'SELECT * FROM t VERSION AS OF ?',
        'CREATE TABLE t (a INT) CLUSTERED BY (a) INTO ? BUCKETS',
        'SELECT * FROM t TABLESAMPLE (BUCKET ? OUT OF ?)',
        'SELECT * FROM t WITH (k = ?)',
        'SELECT INTERVAL ? DAY',
        "SELECT 'a' ?",
        "SELECT ? 'a'",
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
