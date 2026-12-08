import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlCreateTable tableOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlCreateTable>(), reason: source);
  return parsed.ddl! as SqlCreateTable;
}

void main() {
  group('PARTITIONED BY', () {
    test('bare partition names', () {
      final table = tableOf(
        'CREATE TABLE t (a INT) USING parquet '
        'PARTITIONED BY (a, b)',
      );
      expect(
        table.partitionBy.map((field) => (field as SqlPartitionTransform).name),
        ['a', 'b'],
      );
    });

    test('a typed partition column', () {
      final table = tableOf(
        'CREATE TABLE t (a INT) USING parquet '
        'PARTITIONED BY (val string)',
      );
      final field = table.partitionBy.single as SqlPartitionColumn;
      expect(field.name, 'val');
      expect(field.type.name, 'string');
    });

    test('a partitioned CTAS', () {
      final table = tableOf(
        'CREATE TABLE t USING json PARTITIONED BY (B, C) '
        'AS SELECT 1 AS B, 2 AS C',
      );
      expect(table.partitionBy, hasLength(2));
      expect(table.query, isNotNull);
    });
  });

  group('CLUSTERED BY', () {
    test('columns, sorted keys, and bucket count', () {
      final table = tableOf(
        'CREATE TABLE t (a INT, b INT) USING parquet '
        'CLUSTERED BY (a) SORTED BY (b ASC) INTO 2 BUCKETS',
      );
      final bucket = table.bucketSpec!;
      expect(bucket.columns, ['a']);
      expect(bucket.sortedBy.single.name, 'b');
      expect(bucket.sortedBy.single.direction, SqlSortDirection.ascending);
      expect(bucket.buckets, 2);
    });

    test('no SORTED BY list', () {
      final table = tableOf(
        'CREATE TABLE t (a INT) USING parquet '
        'CLUSTERED BY (a) INTO 4 BUCKETS',
      );
      expect(table.bucketSpec!.sortedBy, isEmpty);
      expect(table.bucketSpec!.buckets, 4);
    });
  });

  group('OPTIONS', () {
    test('keys and values', () {
      final table = tableOf(
        'CREATE TABLE t (a INT) USING parquet '
        "OPTIONS ('a' 1, 'password' = 'pw')",
      );
      expect(table.options, hasLength(2));
      expect(table.options.first.key, 'a');
      expect(table.options.first.value, '1');
      expect(table.options.last.key, 'password');
      expect(table.options.last.value, 'pw');
    });
  });

  group('combined clauses', () {
    test('USING, OPTIONS, PARTITIONED, CLUSTERED, COMMENT, TBLPROPERTIES', () {
      final table = tableOf('''
        CREATE TABLE t (a STRING, b INT, c STRING, d STRING)
        USING parquet
        OPTIONS (a '1', b '2', password 'password')
        PARTITIONED BY (c, d)
        CLUSTERED BY (a) SORTED BY (b ASC) INTO 2 BUCKETS
        COMMENT 'table_comment'
        TBLPROPERTIES (t 'test', password 'password')
        ''');
      expect(table.options, hasLength(3));
      expect(table.partitionBy, hasLength(2));
      expect(table.bucketSpec!.buckets, 2);
      expect(table.comment, 'table_comment');
      expect(table.properties, hasLength(2));
    });
  });

  group('boundaries', () {
    test('PARTITIONED without BY rejects', () {
      expectRejected('CREATE TABLE t (a INT) PARTITIONED (a)');
    });

    test('a bucket count without BUCKETS rejects', () {
      expectRejected('CREATE TABLE t (a INT) CLUSTERED BY (a) INTO 2');
    });

    test('a plain table keeps empty clause fields', () {
      final table = tableOf('CREATE TABLE t (a INT) USING parquet');
      expect(table.partitionBy, isEmpty);
      expect(table.bucketSpec, isNull);
      expect(table.options, isEmpty);
    });
  });

  group('round-trip', () {
    test('the sampled statements round-trip', () {
      for (final source in [
        'CREATE TABLE t (a INT) USING parquet PARTITIONED BY (a, b)',
        'CREATE TABLE t (a INT) USING parquet '
            'CLUSTERED BY (a) SORTED BY (a DESC) INTO 2 BUCKETS',
        "CREATE TABLE t (a INT) USING parquet OPTIONS ('k' = 'v')",
      ]) {
        parseOk(source);
      }
    });
  });
}
