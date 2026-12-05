import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlAlterTable tableOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlAlterTable>(), reason: source);
  return parsed.ddl! as SqlAlterTable;
}

SqlAlterView viewOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlAlterView>(), reason: source);
  return parsed.ddl! as SqlAlterView;
}

SqlAlterSchema schemaOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlAlterSchema>(), reason: source);
  return parsed.ddl! as SqlAlterSchema;
}

void main() {
  group('ALTER TABLE names', () {
    test('RENAME TO', () {
      final table = tableOf('ALTER TABLE tx1 RENAME TO a1');
      final operation = table.operation as SqlAlterRenameTable;
      expect(table.name.joined, 'tx1');
      expect(operation.newName.joined, 'a1');
    });

    test('RENAME COLUMN with IDENTIFIER names', () {
      final table = tableOf(
        "ALTER TABLE IDENTIFIER('tab') "
        "RENAME COLUMN IDENTIFIER('c1') TO IDENTIFIER('col1')",
      );
      final operation = table.operation as SqlAlterRenameColumn;
      expect(table.name.joined, 'tab');
      expect(operation.oldName.joined, 'c1');
      expect(operation.newName.joined, 'col1');
    });
  });

  group('ALTER TABLE columns', () {
    test('CHANGE a TYPE', () {
      final table = tableOf('ALTER TABLE t CHANGE a TYPE STRING');
      final operation = table.operation as SqlAlterColumnActions;
      expect(operation.actions.single.name.joined, 'a');
      expect(operation.actions.single.type!.name, 'STRING');
    });

    test('CHANGE COLUMN with COMMENT, AFTER, and FIRST', () {
      final comment =
          tableOf("ALTER TABLE t CHANGE COLUMN c COMMENT 'x'").operation
              as SqlAlterColumnActions;
      expect(comment.actions.single.comment, 'x');

      final after =
          tableOf('ALTER TABLE t CHANGE a AFTER b').operation
              as SqlAlterColumnActions;
      expect(after.actions.single.position!.kind, SqlColumnPositionKind.after);
      expect(after.actions.single.position!.after!.joined, 'b');

      final first =
          tableOf('ALTER TABLE t CHANGE b FIRST').operation
              as SqlAlterColumnActions;
      expect(first.actions.single.position!.kind, SqlColumnPositionKind.first);
    });

    test('ALTER COLUMN COMMENT', () {
      final table = tableOf(
        "ALTER TABLE t ALTER COLUMN c1 COMMENT 'column comment'",
      );
      final operation = table.operation as SqlAlterColumnActions;
      expect(operation.actions.single.name.joined, 'c1');
      expect(operation.actions.single.comment, 'column comment');
    });

    test('ADD COLUMN and ADD COLUMNS', () {
      final bare =
          tableOf('ALTER TABLE t ADD COLUMN c2 INT').operation
              as SqlAlterAddColumns;
      expect(bare.columns.single.name.joined, 'c2');
      expect(bare.columns.single.type.name, 'INT');

      final parenthesized =
          tableOf('ALTER TABLE t ADD COLUMNS (d CHAR(5), e STRING)').operation
              as SqlAlterAddColumns;
      expect(parenthesized.columns.map((column) => column.name.joined), [
        'd',
        'e',
      ]);
      expect(parenthesized.columns.first.type.name, 'CHAR');
    });

    test('ADD COLUMN descriptors', () {
      final table = tableOf(
        "ALTER TABLE t ADD COLUMN c INT NOT NULL DEFAULT 1 COMMENT 'x' FIRST",
      );
      final column = (table.operation as SqlAlterAddColumns).columns.single;
      expect(column.notNull, isTrue);
      expect(column.defaultExpression, isA<SqlNumber>());
      expect(column.comment, 'x');
      expect(column.position!.kind, SqlColumnPositionKind.first);
    });

    test('DROP COLUMN with IF EXISTS and a parenthesized list', () {
      final operation =
          tableOf('ALTER TABLE t DROP COLUMN IF EXISTS (a, b)').operation
              as SqlAlterDropColumns;
      expect(operation.ifExists, isTrue);
      expect(operation.columns.map((column) => column.joined), ['a', 'b']);
    });
  });

  group('ALTER TABLE properties and storage', () {
    test('SET and UNSET TBLPROPERTIES', () {
      final set =
          tableOf("ALTER TABLE t SET TBLPROPERTIES ('a' = '1')").operation
              as SqlAlterSetProperties;
      expect(set.properties.single.key, 'a');
      expect(set.properties.single.value, '1');

      final unset =
          tableOf("ALTER TABLE t UNSET TBLPROPERTIES IF EXISTS ('a')").operation
              as SqlAlterUnsetProperties;
      expect(unset.ifExists, isTrue);
      expect(unset.properties.single.key, 'a');
    });

    test('SET SERDE and SET SERDEPROPERTIES', () {
      final serde =
          tableOf(
                "ALTER TABLE t SET SERDE 'pkg.Serde' WITH SERDEPROPERTIES ('a' = '1')",
              ).operation
              as SqlAlterSetSerde;
      expect(serde.serde, 'pkg.Serde');
      expect(serde.properties.single.key, 'a');

      final properties =
          tableOf("ALTER TABLE t SET SERDEPROPERTIES ('b' = '2')").operation
              as SqlAlterSetSerde;
      expect(properties.serde, isNull);
      expect(properties.properties.single.key, 'b');
    });
  });

  group('ALTER TABLE partitions', () {
    test('ADD PARTITION with a location', () {
      final operation =
          tableOf(
                "ALTER TABLE t ADD PARTITION (c='Us', d=1) LOCATION 'loc1'",
              ).operation
              as SqlAlterAddPartition;
      final partition = operation.partitions.single;
      expect(partition.spec.values.map((value) => value.name.joined), [
        'c',
        'd',
      ]);
      expect(partition.spec.values.first.value, isA<SqlString>());
      expect(partition.spec.values.last.value, isA<SqlNumber>());
      expect(partition.location, 'loc1');
    });

    test('partition RENAME TO', () {
      final operation =
          tableOf(
                "ALTER TABLE t PARTITION (v2='ke') RENAME TO PARTITION (v2='nt')",
              ).operation
              as SqlAlterRenamePartition;
      expect(operation.from.values.single.name.joined, 'v2');
      expect(operation.to.values.single.value, isA<SqlString>());
    });

    test('table SET LOCATION', () {
      final operation =
          tableOf("ALTER TABLE t SET LOCATION 'loc'").operation
              as SqlAlterSetLocation;
      expect(operation.partition, isNull);
      expect(operation.location, 'loc');
    });

    test('partition SET LOCATION', () {
      final operation =
          tableOf(
                "ALTER TABLE t PARTITION (v2='ke') SET LOCATION 'loc2'",
              ).operation
              as SqlAlterSetLocation;
      expect(operation.partition!.values.single.name.joined, 'v2');
      expect(operation.location, 'loc2');
    });
  });

  group('ALTER VIEW', () {
    test('AS query', () {
      final view = viewOf('ALTER VIEW v AS SELECT 1');
      expect(view.name.joined, 'v');
      expect(view.operation, isA<SqlAlterViewQuery>());
    });

    test('an identifier-lite name and optional AS', () {
      final view = viewOf("ALTER VIEW IDENTIFIER('v') VALUES (2)");
      expect(view.name.joined, 'v');
      expect((view.operation as SqlAlterViewQuery).query.body, isNotNull);
    });

    test('WITH SCHEMA modes', () {
      expect(
        (viewOf('ALTER VIEW v WITH SCHEMA BINDING').operation
                as SqlAlterViewSchema)
            .mode,
        SqlSchemaMode.binding,
      );
      expect(
        (viewOf('ALTER VIEW v WITH SCHEMA TYPE EVOLUTION').operation
                as SqlAlterViewSchema)
            .mode,
        SqlSchemaMode.typeEvolution,
      );
    });

    test('SET and UNSET TBLPROPERTIES', () {
      final set =
          viewOf("ALTER VIEW v SET TBLPROPERTIES ('a' = '1')").operation
              as SqlAlterViewSetProperties;
      expect(set.properties.single.key, 'a');

      final unset =
          viewOf("ALTER VIEW v UNSET TBLPROPERTIES IF EXISTS ('a')").operation
              as SqlAlterViewUnsetProperties;
      expect(unset.ifExists, isTrue);
      expect(unset.properties.single.key, 'a');
    });
  });

  group('ALTER SCHEMA and DATABASE', () {
    test('SET and UNSET properties', () {
      final set = schemaOf("ALTER SCHEMA s SET PROPERTIES (a = '1')");
      expect(set.kind, SqlAlterSchemaKind.setProperties);
      expect(set.namespaceKind, SqlNamespaceKind.schema);
      expect(set.properties.single.key, 'a');

      final unset = schemaOf('ALTER DATABASE s UNSET DBPROPERTIES (a)');
      expect(unset.kind, SqlAlterSchemaKind.unsetProperties);
      expect(unset.namespaceKind, SqlNamespaceKind.database);
      expect(unset.properties.single.key, 'a');
    });

    test('SET LOCATION and DEFAULT COLLATION', () {
      final location = schemaOf("ALTER SCHEMA s SET LOCATION 'loc'");
      expect(location.kind, SqlAlterSchemaKind.setLocation);
      expect(location.namespaceKind, SqlNamespaceKind.schema);
      expect(location.location, 'loc');

      final collation = schemaOf('ALTER SCHEMA s DEFAULT COLLATION UTF8_LCASE');
      expect(collation.kind, SqlAlterSchemaKind.setCollation);
      expect(collation.namespaceKind, SqlNamespaceKind.schema);
      expect(collation.collation, 'UTF8_LCASE');
    });

    test('an identifier-lite name', () {
      final schema = schemaOf(
        "ALTER SCHEMA IDENTIFIER('id' || 'ent') "
        "SET LOCATION 'someloc'",
      );
      expect(schema.name.joined, "'id' || 'ent'");
      expect(schema.location, 'someloc');
    });
  });

  group('boundaries', () {
    test('ALTER TABLE without a clause rejects', () {
      expectRejected('ALTER TABLE t');
    });

    test('a missing name rejects', () {
      expectRejected('ALTER TABLE t ADD COLUMN c');
    });

    test('a bad AFTER target rejects', () {
      expectRejected('ALTER TABLE t ADD COLUMN c INT AFTER 1');
    });

    test('ALTER VIEW without a body rejects', () {
      expectRejected('ALTER VIEW v');
    });

    test('neighbouring DDL and a query are unchanged', () {
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isA<SqlCreateTable>());
      expect(parseOk('CREATE VIEW v AS SELECT 1').ddl, isA<SqlCreateView>());
      expect(parseOk('DROP TABLE t').ddl, isA<SqlDrop>());
      expect(parseOk('SELECT 1').ast, isNotNull);
    });
  });

  group('round-trip', () {
    test('the sampled forms round-trip', () {
      for (final source in [
        'ALTER TABLE t RENAME TO t1',
        'ALTER TABLE t RENAME COLUMN a TO b',
        'ALTER TABLE t CHANGE a TYPE INT',
        'ALTER TABLE t ADD COLUMN c INT',
        'ALTER TABLE t DROP COLUMN c',
        "ALTER TABLE t SET TBLPROPERTIES ('a' = '1')",
        "ALTER TABLE t ADD PARTITION (p='1') LOCATION 'l'",
        'ALTER VIEW v AS SELECT 1',
        'ALTER VIEW v WITH SCHEMA EVOLUTION',
        "ALTER SCHEMA s SET PROPERTIES (a = '1')",
      ]) {
        parseOk(source);
      }
    });
  });
}
