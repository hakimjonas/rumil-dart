import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlRelation relationOf(String source) {
  final select = selectOf(parseOk(source));
  final from = select.from!;
  expect(from.relations, hasLength(1), reason: source);
  return from.relations.single;
}

SqlTable tableOf(String source) {
  final relation = relationOf(source);
  expect(relation, isA<SqlTable>(), reason: source);
  return relation as SqlTable;
}

SqlStreamRelation streamOf(String source) {
  final relation = relationOf(source);
  expect(relation, isA<SqlStreamRelation>(), reason: source);
  return relation as SqlStreamRelation;
}

SqlChangelogRelation changelogOf(String source) {
  final relation = relationOf(source);
  expect(relation, isA<SqlChangelogRelation>(), reason: source);
  return relation as SqlChangelogRelation;
}

SqlWatermarkedRelation watermarkedOf(String source) {
  final relation = relationOf(source);
  expect(relation, isA<SqlWatermarkedRelation>(), reason: source);
  return relation as SqlWatermarkedRelation;
}

void main() {
  group('temporal clause', () {
    test('VERSION AS OF an integer', () {
      final table = tableOf('SELECT * FROM t VERSION AS OF 1');
      expect(table.temporal, isNotNull);
      final temporal = table.temporal!;
      expect(temporal.kind, SqlTemporalKind.version);
      expect(temporal.forClause, isFalse);
      expect(temporal.version!.value, '1');
      expect(temporal.version!.integer, isTrue);
      expect(temporal.timestamp, isNull);
      expect(
        table.toString(),
        'SqlTable(t temporal: SqlTemporalClause(version, forClause: false, '
        'version: SqlVersion(1)))',
      );
    });

    test('FOR SYSTEM_VERSION AS OF a string', () {
      final table = tableOf("SELECT * FROM t FOR SYSTEM_VERSION AS OF 'v1'");
      final temporal = table.temporal!;
      expect(temporal.kind, SqlTemporalKind.systemVersion);
      expect(temporal.forClause, isTrue);
      expect(temporal.version!.value, 'v1');
      expect(temporal.version!.integer, isFalse);
    });

    test('TIMESTAMP AS OF a value expression', () {
      final table = tableOf("SELECT * FROM t TIMESTAMP AS OF '2020-01-01'");
      final temporal = table.temporal!;
      expect(temporal.kind, SqlTemporalKind.timestamp);
      expect(temporal.forClause, isFalse);
      expect(temporal.timestamp, isA<SqlString>());
      expect(temporal.version, isNull);
    });

    test('FOR SYSTEM_TIME AS OF a function call', () {
      final table = tableOf(
        'SELECT * FROM t FOR SYSTEM_TIME AS OF current_timestamp()',
      );
      final temporal = table.temporal!;
      expect(temporal.kind, SqlTemporalKind.systemTime);
      expect(temporal.forClause, isTrue);
      expect(temporal.timestamp, isA<SqlFunctionCall>());
    });
  });

  group('changes clause', () {
    test('CHANGES FROM VERSION with no end bound', () {
      final changelog = changelogOf('SELECT * FROM t CHANGES FROM VERSION 1');
      final start = changelog.changes.start!;
      expect(start.kind, SqlTemporalKind.version);
      expect(start.version!.value, '1');
      expect(start.boundary, isNull);
      expect(changelog.changes.end, isNull);
      expect(
        changelog.toString(),
        'SqlChangelogRelation(SqlTable(t), '
        'SqlChangesClause(start: SqlChangesBound(version, '
        'version: SqlVersion(1)), end: null))',
      );
    });

    test('CHANGES FROM SYSTEM_VERSION EXCLUSIVE TO VERSION INCLUSIVE', () {
      final changelog = changelogOf(
        'SELECT * FROM t CHANGES FROM SYSTEM_VERSION 1 EXCLUSIVE '
        'TO VERSION 2 INCLUSIVE',
      );
      final start = changelog.changes.start!;
      final end = changelog.changes.end!;
      expect(start.kind, SqlTemporalKind.systemVersion);
      expect(start.boundary, SqlChangesBoundary.exclusive);
      expect(end.kind, SqlTemporalKind.version);
      expect(end.boundary, SqlChangesBoundary.inclusive);
    });

    test('CHANGES FROM TIMESTAMP TO TIMESTAMP', () {
      final changelog = changelogOf(
        "SELECT * FROM t CHANGES FROM TIMESTAMP '2020-01-01' "
        "TO TIMESTAMP '2020-01-02'",
      );
      expect(changelog.changes.start!.kind, SqlTemporalKind.timestamp);
      expect(changelog.changes.start!.timestamp, isA<SqlString>());
      expect(changelog.changes.end!.kind, SqlTemporalKind.timestamp);
      expect(changelog.changes.end!.timestamp, isA<SqlString>());
    });

    test('CHANGES FROM TIMESTAMP EXCLUSIVE with an end boundary', () {
      final changelog = changelogOf(
        "SELECT * FROM t CHANGES FROM TIMESTAMP '2020-01-01' EXCLUSIVE "
        'TO SYSTEM_TIME current_timestamp() EXCLUSIVE',
      );
      expect(changelog.changes.start!.boundary, SqlChangesBoundary.exclusive);
      expect(changelog.changes.end!.kind, SqlTemporalKind.systemTime);
      expect(changelog.changes.end!.boundary, SqlChangesBoundary.exclusive);
    });
  });

  group('STREAM relation', () {
    test('STREAM name', () {
      final stream = streamOf('SELECT * FROM STREAM t');
      expect(stream.source, isA<SqlTable>());
      expect((stream.source as SqlTable).name.joined, 't');
      expect(stream.parenthesized, isFalse);
      expect(stream.toString(), 'SqlStreamRelation(SqlTable(t))');
    });

    test('STREAM (name)', () {
      final stream = streamOf('SELECT * FROM STREAM (t)');
      expect((stream.source as SqlTable).name.joined, 't');
      expect(stream.parenthesized, isTrue);
    });

    test('STREAM table function', () {
      final stream = streamOf('SELECT * FROM STREAM f()');
      expect(stream.source, isA<SqlTableFunction>());
      expect((stream.source as SqlTableFunction).name.joined, 'f');
      expect(stream.parenthesized, isFalse);
    });

    test('STREAM (table function)', () {
      final stream = streamOf('SELECT * FROM STREAM (f())');
      expect(stream.source, isA<SqlTableFunction>());
      expect(stream.parenthesized, isTrue);
    });

    test('STREAM bare CHANGES has no start', () {
      final stream = streamOf('SELECT * FROM STREAM t CHANGES');
      expect(stream.changes, isNotNull);
      expect(stream.changes!.start, isNull);
    });

    test('STREAM CHANGES FROM VERSION', () {
      final stream = streamOf('SELECT * FROM STREAM t CHANGES FROM VERSION 1');
      expect(stream.changes!.start!.kind, SqlTemporalKind.version);
      expect(stream.changes!.start!.version!.value, '1');
    });

    test('STREAM WITH options, identified-by, watermark, and alias', () {
      final stream = streamOf(
        "SELECT * FROM STREAM t CHANGES FROM VERSION 1 WITH (k = 'v') "
        'IDENTIFIED BY src '
        'WATERMARK c DELAY OF INTERVAL 1 SECOND AS s',
      );
      expect(stream.changes!.start!.version!.value, '1');
      expect(stream.options!.properties.single.key, 'k');
      expect(stream.identifiedBy!.source, 'src');
      expect(stream.watermark!.column, isA<SqlColumn>());
      expect(stream.watermark!.delay, isA<SqlIntervalMulti>());
      expect(stream.source.alias!.name, 's');
    });

    test('STREAM table function carries identified-by', () {
      final stream = streamOf('SELECT * FROM STREAM f() IDENTIFIED BY src');
      expect(stream.identifiedBy!.source, 'src');
    });
  });

  group('watermark clause', () {
    test('a table watermark', () {
      final watermarked = watermarkedOf(
        'SELECT * FROM t WATERMARK c DELAY OF INTERVAL 1 SECOND',
      );
      expect(watermarked.relation, isA<SqlTable>());
      expect(watermarked.watermark.column, isA<SqlColumn>());
      expect(watermarked.watermark.delay, isA<SqlIntervalMulti>());
      expect(
        watermarked.toString(),
        'SqlWatermarkedRelation(SqlTable(t), '
        'SqlWatermarkClause(SqlColumn(c) DELAY OF '
        'SqlIntervalMulti(1 SECOND)))',
      );
    });

    test('a parenthesized relation watermark', () {
      final watermarked = watermarkedOf(
        'SELECT * FROM (t) WATERMARK c DELAY OF INTERVAL 1 SECOND',
      );
      expect(watermarked.relation, isA<SqlTable>());
      expect((watermarked.relation as SqlTable).name.joined, 't');
    });

    test('a subquery watermark with a sample before it', () {
      final watermarked = watermarkedOf(
        'SELECT * FROM (SELECT 1) TABLESAMPLE (10 PERCENT) '
        'WATERMARK c DELAY OF INTERVAL 1 SECOND AS x',
      );
      expect(watermarked.relation, isA<SqlSampledRelation>());
      expect(watermarked.relation.alias!.name, 'x');
    });
  });

  group('identified-by and WITH options', () {
    test('a table WITH options', () {
      final table = tableOf("SELECT * FROM t WITH (k = 'v')");
      expect(table.options!.properties.single.key, 'k');
      expect(table.options!.properties.single.value, 'v');
      expect(table.options!.properties.single.hasEquals, isTrue);
    });

    test('a table function identified-by', () {
      final relation = relationOf('SELECT * FROM f() IDENTIFIED BY src');
      expect(relation, isA<SqlIdentifiedByRelation>());
      final identified = relation as SqlIdentifiedByRelation;
      expect(identified.relation, isA<SqlTableFunction>());
      expect(identified.identifiedBy.source, 'src');
    });

    test('a table function watermark', () {
      final relation = relationOf(
        'SELECT * FROM f() WATERMARK c DELAY OF INTERVAL 1 SECOND',
      );
      expect(relation, isA<SqlWatermarkedRelation>());
      expect(
        (relation as SqlWatermarkedRelation).relation,
        isA<SqlTableFunction>(),
      );
    });
  });

  group('clause order', () {
    test('a table orders temporal, options, sample, watermark, alias', () {
      final relation = relationOf(
        "SELECT * FROM t VERSION AS OF 1 WITH (k = 'v') "
        'TABLESAMPLE (10 PERCENT) '
        'WATERMARK c DELAY OF INTERVAL 1 SECOND AS x',
      );
      expect(relation, isA<SqlWatermarkedRelation>());
      final sampled = (relation as SqlWatermarkedRelation).relation;
      expect(sampled, isA<SqlSampledRelation>());
      final table = (sampled as SqlSampledRelation).relation as SqlTable;
      expect(table.temporal!.version!.value, '1');
      expect(table.options!.properties.single.key, 'k');
      expect(table.alias!.name, 'x');
    });

    test('a changelog orders changes before options and alias', () {
      final changelog = changelogOf(
        "SELECT * FROM t CHANGES FROM VERSION 1 WITH (k = 'v') AS x",
      );
      expect(changelog.table.options!.properties.single.key, 'k');
      expect(changelog.table.alias!.name, 'x');
    });

    test('an out-of-order WITH after WATERMARK rejects', () {
      expectRejected(
        'SELECT * FROM t WATERMARK c DELAY OF INTERVAL 1 SECOND '
        "WITH (k = 'v')",
      );
    });
  });

  group('alias fallbacks', () {
    test('t VERSION is a table alias', () {
      final table = tableOf('SELECT * FROM t VERSION');
      expect(table.temporal, isNull);
      expect(table.alias!.name, 'VERSION');
    });

    test('t changes is a table alias', () {
      final table = tableOf('SELECT * FROM t changes');
      expect(table.alias!.name, 'changes');
    });

    test('stream alone is a table name', () {
      final table = tableOf('SELECT * FROM stream');
      expect(table.name.joined, 'stream');
      expect(table.alias, isNull);
    });

    test('a table function keeps its alias', () {
      final relation = relationOf('SELECT * FROM f() t');
      expect(relation, isA<SqlTableFunction>());
      expect(relation.alias!.name, 't');
    });
  });

  group('rejections', () {
    test('VERSION AS OF with no value rejects', () {
      expectRejected('SELECT * FROM t VERSION AS OF');
    });

    test('CHANGES FROM with no version rejects', () {
      expectRejected('SELECT * FROM t CHANGES FROM');
    });

    test('WATERMARK DELAY with no interval rejects', () {
      expectRejected('SELECT * FROM t WATERMARK c DELAY');
    });

    test('STREAM with no source name rejects', () {
      expectRejected('SELECT * FROM STREAM (t');
      expectRejected('SELECT * FROM STREAM (SELECT 1)');
    });

    test('IDENTIFIED BY with no name rejects', () {
      expectRejected('SELECT * FROM STREAM t IDENTIFIED BY');
    });

    test('WITH with an empty or malformed property list rejects', () {
      expectRejected('SELECT * FROM t WITH ()');
      expectRejected('SELECT * FROM t WITH (k =)');
    });
  });

  group('exceptClause', () {
    test('SELECT * EXCEPT (a) names the clause', () {
      final select = selectOf(parseOk('SELECT * EXCEPT (a) FROM t'));
      expect(select.items.single, isA<SqlStarItem>());
      final star = select.items.single as SqlStarItem;
      expect(star.excluded, hasLength(1));
      expect(star.excluded.single.joined, 'a');
    });
  });

  group('VALUES as a table name', () {
    test('values at end of input is the table', () {
      final table = tableOf('SELECT * FROM values');
      expect(table.name.joined, 'values');
      expect(table.alias, isNull);
    });

    test('values v and values AS v are the table with the alias', () {
      for (final source in [
        'SELECT * FROM values v',
        'SELECT * FROM values AS v',
      ]) {
        final table = tableOf(source);
        expect(table.name.joined, 'values', reason: source);
        expect(table.alias!.name, 'v', reason: source);
      }
    });

    test('values with a temporal clause is the table', () {
      final table = tableOf('SELECT * FROM values VERSION AS OF 1');
      expect(table.name.joined, 'values');
      expect(table.temporal!.version!.value, '1');
      expect(table.alias, isNull);
    });

    test('values with options, sample, or watermark is the table', () {
      final options = tableOf("SELECT * FROM values WITH (k = 'v')");
      expect(options.options!.properties.single.key, 'k');

      final sampled = relationOf(
        'SELECT * FROM values TABLESAMPLE (10 PERCENT)',
      );
      expect(sampled, isA<SqlSampledRelation>());
      expect((sampled as SqlSampledRelation).relation, isA<SqlTable>());

      final watermarked = watermarkedOf(
        'SELECT * FROM values WATERMARK c DELAY OF INTERVAL 1 SECOND',
      );
      expect((watermarked.relation as SqlTable).name.joined, 'values');
    });

    test('values WHERE true is the table with the WHERE clause', () {
      final select = selectOf(parseOk('SELECT * FROM values WHERE true'));
      expect((select.from!.relations.single as SqlTable).name.joined, 'values');
      expect(select.where, isA<SqlBoolean>());
    });

    test('VALUES a at end is the table aliased a', () {
      final table = tableOf('SELECT * FROM VALUES a');
      expect(table.name.joined, 'VALUES');
      expect(table.alias!.name, 'a');
      expect(table.toString(), 'SqlTable(VALUES AS a)');
    });

    test('VALUES a, b is the table aliased a followed by b', () {
      final select = selectOf(parseOk('SELECT * FROM VALUES a, b'));
      final relations = select.from!.relations;
      expect(relations, hasLength(2));
      expect((relations[0] as SqlTable).name.joined, 'VALUES');
      expect(relations[0].alias!.name, 'a');
      expect((relations[1] as SqlTable).name.joined, 'b');
    });

    test('VALUES a b is the inline table VALUES a aliased b', () {
      final relation = relationOf('SELECT * FROM VALUES a b');
      expect(relation, isA<SqlInlineTable>());
      final inline = relation as SqlInlineTable;
      expect(inline.alias!.name, 'b');
      expect(inline.rows.single.single, isA<SqlColumn>());
    });

    test('the inline-table forms stay inline', () {
      for (final source in [
        'SELECT * FROM VALUES (1)',
        'SELECT * FROM VALUES 1',
        'SELECT * FROM VALUES 1, 2 AS t(a)',
      ]) {
        expect(relationOf(source), isA<SqlInlineTable>(), reason: source);
      }
    });
  });

  group('STREAM fallback', () {
    test('stream VERSION AS OF 1 is the table stream', () {
      final table = tableOf('SELECT * FROM stream VERSION AS OF 1');
      expect(table.name.joined, 'stream');
      expect(table.temporal!.version!.value, '1');
    });

    test('stream CHANGES FROM VERSION 1 is the changelog of stream', () {
      final changelog = changelogOf(
        'SELECT * FROM stream CHANGES FROM VERSION 1',
      );
      expect(changelog.table.name.joined, 'stream');
      expect(changelog.changes.start!.version!.value, '1');
    });

    test('stream WATERMARK is the table stream with the watermark', () {
      final watermarked = watermarkedOf(
        'SELECT * FROM stream WATERMARK c DELAY OF INTERVAL 1 SECOND',
      );
      expect((watermarked.relation as SqlTable).name.joined, 'stream');
    });

    test('stream AS s stays a stream of the table AS aliased s', () {
      final stream = streamOf('SELECT * FROM stream AS s');
      final table = stream.source as SqlTable;
      expect(table.name.joined, 'AS');
      expect(table.alias!.name, 's');
      expect(stream.toString(), 'SqlStreamRelation(SqlTable(AS AS s))');
    });

    test('stream t stays a stream of t', () {
      final stream = streamOf('SELECT * FROM stream t');
      expect((stream.source as SqlTable).name.joined, 't');
    });
  });

  group('version stringLit', () {
    test('adjacent string literals coalesce into one string version', () {
      final table = tableOf("SELECT * FROM t VERSION AS OF 'a' 'b'");
      final version = table.temporal!.version!;
      expect(version.value, 'ab');
      expect(version.integer, isFalse);
      expect(
        table.temporal.toString(),
        'SqlTemporalClause(version, forClause: false, '
        "version: SqlVersion('ab'))",
      );
    });

    test("'1' stays a string version, distinct from the integer 1", () {
      final table = tableOf("SELECT * FROM t VERSION AS OF '1'");
      final version = table.temporal!.version!;
      expect(version.value, '1');
      expect(version.integer, isFalse);
    });

    test('a decimal or negative version rejects', () {
      expectRejected('SELECT * FROM t VERSION AS OF 1.5');
      expectRejected('SELECT * FROM t VERSION AS OF -1');
    });
  });
}
