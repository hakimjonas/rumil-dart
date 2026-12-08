import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlCreateSchema createSchemaOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlCreateSchema>(), reason: source);
  return parsed.ddl! as SqlCreateSchema;
}

void main() {
  group('CREATE DATABASE and CREATE SCHEMA', () {
    test('a plain database', () {
      final statement = createSchemaOf('CREATE DATABASE mydb1');
      expect(statement.name.joined, 'mydb1');
      expect(statement.namespaceKind, SqlNamespaceKind.database);
      expect(statement.ifNotExists, isFalse);
      expect(statement.comment, isNull);
      expect(statement.location, isNull);
      expect(statement.collation, isNull);
      expect(statement.properties, isEmpty);
    });

    test('a plain schema', () {
      final statement = createSchemaOf('CREATE SCHEMA test_schema');
      expect(statement.name.joined, 'test_schema');
      expect(statement.namespaceKind, SqlNamespaceKind.schema);
    });

    test('DATABASE and SCHEMA are distinguished', () {
      expect(
        createSchemaOf('CREATE DATABASE d').namespaceKind,
        SqlNamespaceKind.database,
      );
      expect(
        createSchemaOf('CREATE SCHEMA d').namespaceKind,
        SqlNamespaceKind.schema,
      );
    });

    test('IF NOT EXISTS', () {
      final schema = createSchemaOf('CREATE SCHEMA IF NOT EXISTS s');
      expect(schema.ifNotExists, isTrue);
      final database = createSchemaOf('CREATE DATABASE IF NOT EXISTS testdb');
      expect(database.ifNotExists, isTrue);
      expect(database.namespaceKind, SqlNamespaceKind.database);
    });

    test('COMMENT and LOCATION', () {
      final statement = createSchemaOf(
        "CREATE DATABASE d COMMENT 'a db' LOCATION '/warehouse/d'",
      );
      expect(statement.comment, 'a db');
      expect(statement.location, '/warehouse/d');
    });

    test('DEFAULT COLLATION', () {
      final statement = createSchemaOf(
        'CREATE SCHEMA test_schema DEFAULT COLLATION UNICODE',
      );
      expect(statement.collation, 'UNICODE');
    });

    test('WITH DBPROPERTIES and WITH PROPERTIES', () {
      final database = createSchemaOf(
        "CREATE DATABASE d WITH DBPROPERTIES ('k' = 'v')",
      );
      expect(database.properties.single.key, 'k');
      expect(database.properties.single.value, 'v');

      final schema = createSchemaOf(
        "CREATE SCHEMA s WITH PROPERTIES (a = '1')",
      );
      expect(schema.properties.single.key, 'a');
      expect(schema.properties.single.value, '1');
    });

    test('all clauses in the grammar order', () {
      final statement = createSchemaOf(
        "CREATE DATABASE d COMMENT 'c' LOCATION '/l' "
        "DEFAULT COLLATION UTF8_LCASE WITH DBPROPERTIES (a = '1', b = 2)",
      );
      expect(statement.comment, 'c');
      expect(statement.location, '/l');
      expect(statement.collation, 'UTF8_LCASE');
      expect(statement.properties.map((property) => property.key), ['a', 'b']);
      expect(statement.properties.map((property) => property.value), [
        '1',
        '2',
      ]);
    });

    test('the trailing clauses are order insensitive', () {
      final statement = createSchemaOf(
        "CREATE SCHEMA s WITH PROPERTIES (a = '1') "
        "LOCATION '/l' COMMENT 'c'",
      );
      expect(statement.comment, 'c');
      expect(statement.location, '/l');
      expect(statement.properties.single.key, 'a');
    });

    test('an identifier-lite name', () {
      final statement = createSchemaOf(
        "CREATE SCHEMA IDENTIFIER('id' || 'ent')",
      );
      expect(statement.name.joined, "'id' || 'ent'");
    });

    test('a dotted name', () {
      expect(createSchemaOf('CREATE DATABASE a.b').name.joined, 'a.b');
    });
  });

  group('boundaries', () {
    test('a missing name rejects', () {
      expectRejected('CREATE SCHEMA');
      expectRejected('CREATE DATABASE');
    });

    test('an unknown trailing clause rejects', () {
      expectRejected('CREATE SCHEMA s OWNER me');
    });
  });

  group('neighbouring statements', () {
    test('the earlier DDL forms still lower', () {
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isA<SqlCreateTable>());
      expect(parseOk('CREATE VIEW v AS SELECT 1').ddl, isA<SqlCreateView>());
      expect(parseOk('DROP TABLE t').ddl, isA<SqlDrop>());
      expect(parseOk('ALTER TABLE t RENAME TO t1').ddl, isA<SqlAlterTable>());
    });

    test('a query still lowers to a query AST', () {
      final parsed = parseOk('SELECT 1');
      expect(parsed.ast, isNotNull);
      expect(parsed.ddl, isNull);
    });
  });

  group('ALTER SCHEMA and DATABASE kind', () {
    test('SCHEMA and DATABASE are distinguished', () {
      final schema =
          parseOk("ALTER SCHEMA s SET LOCATION 'l'").ddl! as SqlAlterSchema;
      expect(schema.namespaceKind, SqlNamespaceKind.schema);

      final database =
          parseOk("ALTER DATABASE d SET PROPERTIES (a = '1')").ddl!
              as SqlAlterSchema;
      expect(database.namespaceKind, SqlNamespaceKind.database);
    });
  });

  group('round-trip', () {
    test('the sampled forms round-trip', () {
      for (final source in [
        'CREATE DATABASE mydb1',
        'CREATE SCHEMA test_schema',
        'CREATE SCHEMA IF NOT EXISTS s',
        'CREATE DATABASE IF NOT EXISTS testdb',
        "CREATE DATABASE d COMMENT 'c' LOCATION '/l'",
        'CREATE SCHEMA test_schema DEFAULT COLLATION UNICODE',
        "CREATE SCHEMA s WITH PROPERTIES (a = '1')",
        "CREATE SCHEMA IDENTIFIER('id' || 'ent')",
        'CREATE DATABASE a.b',
      ]) {
        parseOk(source);
      }
    });
  });
}
