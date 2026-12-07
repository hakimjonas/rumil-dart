import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlDml dmlOf(String source) {
  final dml = parseOk(source).dml;
  expect(dml, isNotNull, reason: source);
  return dml!;
}

SqlMetadata metadataOf(String source) {
  final metadata = parseOk(source).metadata;
  expect(metadata, isNotNull, reason: source);
  return metadata!;
}

void main() {
  group('hints', () {
    test('SELECT /*+ BROADCAST(t) */ parses and round-trips', () {
      const source = 'SELECT /*+ BROADCAST(t) */ * FROM t';
      final parsed = parseOk(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
      expect(parsed.ast!.select.items.single, isA<SqlStarItem>());
    });

    test('a hint with parameters and no comma', () {
      expect(
        parseOk('SELECT /*+ COALESCE(1) */ 1').ast!.select.items,
        hasLength(1),
      );
      expect(
        parseOk('SELECT /*+ REPARTITION(1), BROADCAST(t) */ * FROM t'),
        isNotNull,
      );
      expect(
        parseOk('SELECT /*+ REPARTITION(1) BROADCAST(t) */ * FROM t'),
        isNotNull,
      );
    });

    test('a hint does not change the SELECT AST', () {
      final hinted =
          parseOk('SELECT /*+ BROADCAST(t) */ 1').ast!.body.toString();
      final plain = parseOk('SELECT 1').ast!.body.toString();
      expect(hinted, plain);
    });

    test('a hint works after a pipe SELECT and a nested SELECT', () {
      parseOk('TABLE t |> SELECT /*+ repartition(3) */ *');
      parseOk(
        'SELECT a, sum(b) FROM (SELECT /*+ REPARTITION(1) */ a, b FROM t) '
        'GROUP BY a',
      );
    });

    test('/*+ */ with no statement rejects', () {
      expectRejected('SELECT /*+ */ 1');
      expectRejected('SELECT /*+ */');
    });

    test('IDENTIFIER inside a hint is still rejected', () {
      expectRejected(
        "SELECT /*+ IDENTIFIER('BROADCAST')(hint_test) */ * FROM hint_test",
      );
      expectRejected(
        "SELECT /*+ IDENTIFIER('MERGE')(hint_test) */ * FROM hint_test",
      );
    });

    test('a plain block comment is still trivia', () {
      expect(parseOk('SELECT /* c */ 1').ast!.select.items, hasLength(1));
      expect(parseOk('SELECT 1 /* c */').ast!.select.items, hasLength(1));
    });
  });

  group('MERGE WHEN NOT MATCHED BY SOURCE', () {
    test('DELETE with and without a condition', () {
      final delete =
          dmlOf(
                'MERGE INTO t USING s ON t.a = s.a '
                'WHEN NOT MATCHED BY SOURCE THEN DELETE',
              )
              as SqlMerge;
      final action = delete.actions.single as SqlMergeDeleteBySource;
      expect(action.condition, isNull);

      final conditioned =
          dmlOf(
                'MERGE INTO t USING s ON t.a = s.a '
                'WHEN NOT MATCHED BY SOURCE AND t.b = 1 THEN DELETE',
              )
              as SqlMerge;
      final guarded = conditioned.actions.single as SqlMergeDeleteBySource;
      expect(guarded.condition, isA<SqlBinary>());
    });

    test('UPDATE SET with assignments', () {
      final merge =
          dmlOf(
                'MERGE INTO t USING s ON t.a = s.a '
                'WHEN NOT MATCHED BY SOURCE THEN UPDATE SET x = 1, y = 2',
              )
              as SqlMerge;
      final action = merge.actions.single as SqlMergeUpdateSetBySource;
      expect(action.assignments, hasLength(2));
      expect(action.assignments.first.name.joined, 'x');
    });

    test('the matched and not-matched clauses keep their order', () {
      final merge =
          dmlOf(
                'MERGE INTO t USING s ON t.a = s.a '
                'WHEN MATCHED THEN DELETE '
                'WHEN NOT MATCHED THEN INSERT * '
                'WHEN NOT MATCHED BY SOURCE THEN DELETE',
              )
              as SqlMerge;
      expect(merge.actions, hasLength(3));
      expect(merge.actions[0], isA<SqlMergeDelete>());
      expect(merge.actions[1], isA<SqlMergeInsertStar>());
      expect(merge.actions[2], isA<SqlMergeDeleteBySource>());
    });
  });

  group('INSERT INTO ... REPLACE', () {
    test('REPLACE WHERE and REPLACE ON', () {
      final where =
          dmlOf('INSERT INTO t REPLACE WHERE a > 5 SELECT * FROM s')
              as SqlInsert;
      final whereReplace = where.replace as SqlInsertReplaceCondition;
      expect(whereReplace.on, isFalse);
      expect(whereReplace.condition, isA<SqlBinary>());

      final on =
          dmlOf('INSERT INTO t REPLACE ON a = 5 SELECT * FROM s') as SqlInsert;
      expect((on.replace as SqlInsertReplaceCondition).on, isTrue);
    });

    test('REPLACE USING takes a column list', () {
      final insert =
          dmlOf('INSERT INTO t REPLACE USING (a, b) SELECT * FROM s')
              as SqlInsert;
      final using = insert.replace as SqlInsertReplaceUsing;
      expect(using.columns.map((name) => name.joined), ['a', 'b']);
    });

    test('BY NAME, a target alias, and options before REPLACE', () {
      final byName =
          dmlOf('INSERT INTO t BY NAME REPLACE WHERE a > 5 SELECT * FROM s')
              as SqlInsert;
      expect(byName.byName, isTrue);

      final aliased =
          dmlOf('INSERT INTO t AS x REPLACE ON a = 5 SELECT * FROM s')
              as SqlInsert;
      expect(aliased.targetAlias!.name, 'x');

      final optioned =
          dmlOf("INSERT INTO t WITH (k = 'v') REPLACE WHERE a > 5 SELECT * FROM s")
              as SqlInsert;
      expect(optioned.options.single.key, 'k');
    });

    test('WITH SCHEMA EVOLUTION before INTO', () {
      final insert =
          dmlOf('INSERT WITH SCHEMA EVOLUTION INTO t VALUES (1)') as SqlInsert;
      expect(insert.withSchemaEvolution, isTrue);
      expect(insert.overwrite, isFalse);

      final replace =
          dmlOf(
                'INSERT WITH SCHEMA EVOLUTION INTO t BY NAME '
                'REPLACE USING (a) SELECT * FROM s',
              )
              as SqlInsert;
      expect(replace.withSchemaEvolution, isTrue);
    });
  });

  group('INSERT OVERWRITE DIRECTORY', () {
    test('the Hive directory form', () {
      final insert =
          dmlOf("INSERT OVERWRITE DIRECTORY '/tmp/x' SELECT 1")
              as SqlInsertDirectory;
      expect(insert.local, isFalse);
      expect(insert.path, '/tmp/x');
      expect(insert.rowFormat, isNull);
      expect(insert.fileFormat, isNull);
    });

    test('LOCAL, ROW FORMAT, and STORED AS', () {
      final serde =
          dmlOf(
                "INSERT OVERWRITE LOCAL DIRECTORY '/tmp/x' "
                "ROW FORMAT SERDE 's' STORED AS ORC SELECT 1",
              )
              as SqlInsertDirectory;
      expect(serde.local, isTrue);
      expect(serde.rowFormat, isA<SqlSerdeRowFormat>());
      final stored = serde.fileFormat as SqlStoredAsFormat;
      expect((stored.format as SqlGenericFileFormat).name, 'ORC');
    });

    test('STORED BY a storage handler', () {
      final insert =
          dmlOf(
                "INSERT OVERWRITE DIRECTORY '/tmp/x' STORED BY 'h' "
                "WITH SERDEPROPERTIES (k = 'v') SELECT 1",
              )
              as SqlInsertDirectory;
      final stored = insert.fileFormat as SqlStoredByHandler;
      expect(stored.handler.handler, 'h');
      expect(stored.handler.properties.single.key, 'k');
    });

    test('INPUTFORMAT and OUTPUTFORMAT', () {
      final insert =
          dmlOf(
                "INSERT OVERWRITE DIRECTORY '/tmp/x' "
                "STORED AS INPUTFORMAT 'a' OUTPUTFORMAT 'b' SELECT 1",
              )
              as SqlInsertDirectory;
      final format = (insert.fileFormat as SqlStoredAsFormat).format;
      final io = format as SqlInputOutputFormat;
      expect(io.input, 'a');
      expect(io.output, 'b');
    });

    test('the table-provider form with OPTIONS', () {
      final insert =
          dmlOf(
                "INSERT OVERWRITE DIRECTORY '/tmp/x' USING parquet "
                "OPTIONS (k = 'v') SELECT 1",
              )
              as SqlInsertDirectory;
      expect(insert.tableProvider!.joined, 'parquet');
      expect(insert.options.single.key, 'k');

      final noPath =
          dmlOf('INSERT OVERWRITE DIRECTORY USING parquet SELECT 1')
              as SqlInsertDirectory;
      expect(noPath.path, isNull);
      expect(noPath.tableProvider!.joined, 'parquet');
    });
  });

  group('SHOW namespaces', () {
    test('DATABASES, SCHEMAS, and NAMESPACES', () {
      final databases = metadataOf('SHOW DATABASES') as SqlShow;
      expect(databases.kind, SqlShowKind.databases);

      final schemas = metadataOf('SHOW SCHEMAS') as SqlShow;
      expect(schemas.kind, SqlShowKind.schemas);

      final namespaces = metadataOf('SHOW NAMESPACES') as SqlShow;
      expect(namespaces.kind, SqlShowKind.namespaces);
    });

    test('the namespace and pattern suffixes', () {
      final show = metadataOf("SHOW SCHEMAS IN ns LIKE 'x*'") as SqlShow;
      expect(show.namespace!.joined, 'ns');
      expect(show.pattern, 'x*');

      final from = metadataOf('SHOW NAMESPACES FROM ns') as SqlShow;
      expect(from.namespace!.joined, 'ns');
    });
  });
}
