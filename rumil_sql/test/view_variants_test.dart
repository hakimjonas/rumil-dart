import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlCreateView viewOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlCreateView>(), reason: source);
  return parsed.ddl! as SqlCreateView;
}

void main() {
  group('temporary views', () {
    test('TEMPORARY', () {
      final view = viewOf('CREATE TEMPORARY VIEW v AS SELECT 1');
      expect(view.temporary, isTrue);
      expect(view.global, isFalse);
    });

    test('TEMP', () {
      final view = viewOf('CREATE TEMP VIEW v AS SELECT 1');
      expect(view.temporary, isTrue);
    });

    test('GLOBAL TEMPORARY', () {
      final view = viewOf('CREATE GLOBAL TEMPORARY VIEW v AS SELECT 1');
      expect(view.global, isTrue);
      expect(view.temporary, isTrue);
    });

    test('CREATE GLOBAL VIEW rejects', () {
      expect(
        parseSql('CREATE GLOBAL VIEW v AS SELECT 1'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });

    test('a dotted temporary view name rejects', () {
      expect(
        parseSql(
          "CREATE TEMPORARY VIEW IDENTIFIER('default.v')(c1) AS VALUES(1)",
        ),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });
  });

  group('WITH SCHEMA', () {
    test('BINDING', () {
      final view = viewOf(
        'CREATE OR REPLACE VIEW v WITH SCHEMA BINDING AS SELECT 1',
      );
      expect(view.schemaMode, SqlSchemaMode.binding);
    });

    test('COMPENSATION', () {
      final view = viewOf(
        'CREATE OR REPLACE VIEW v WITH SCHEMA COMPENSATION '
        'AS SELECT 1',
      );
      expect(view.schemaMode, SqlSchemaMode.compensation);
    });

    test('EVOLUTION', () {
      final view = viewOf(
        'CREATE OR REPLACE VIEW v WITH SCHEMA EVOLUTION AS SELECT 1',
      );
      expect(view.schemaMode, SqlSchemaMode.evolution);
    });

    test('TYPE EVOLUTION', () {
      final view = viewOf(
        'CREATE OR REPLACE VIEW v WITH SCHEMA TYPE EVOLUTION '
        'AS SELECT 1',
      );
      expect(view.schemaMode, SqlSchemaMode.typeEvolution);
    });
  });

  group('other view clauses', () {
    test('DEFAULT COLLATION', () {
      final view = viewOf(
        'CREATE VIEW v DEFAULT COLLATION UNICODE AS SELECT 1',
      );
      expect(view.collation, 'UNICODE');
    });

    test('TBLPROPERTIES', () {
      final view = viewOf(
        "CREATE VIEW v TBLPROPERTIES ('a' = '1') AS SELECT 1",
      );
      expect(view.properties.single.key, 'a');
      expect(view.properties.single.value, '1');
    });

    test('an identifier-lite view name', () {
      final view = viewOf("CREATE VIEW IDENTIFIER('a.b.c')(c1) AS VALUES(1)");
      expect(view.name.parts, ['a', 'b', 'c']);
      expect(view.columns.single.name, 'c1');
    });

    test('a datasource temp view is still out of the subset', () {
      expect(
        parseSql('CREATE TEMPORARY VIEW d USING parquet'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });
  });

  group('round-trip', () {
    test('the sampled forms round-trip', () {
      for (final source in [
        'CREATE TEMP VIEW v AS SELECT 1',
        'CREATE GLOBAL TEMPORARY VIEW v AS SELECT 1',
        'CREATE OR REPLACE VIEW v WITH SCHEMA BINDING AS SELECT 1',
        'CREATE OR REPLACE VIEW v WITH SCHEMA TYPE EVOLUTION AS SELECT 1',
        'CREATE VIEW v DEFAULT COLLATION UNICODE AS SELECT 1',
        "CREATE VIEW v TBLPROPERTIES ('a' = '1') AS SELECT 1",
        "CREATE VIEW IDENTIFIER('a.b.c')(c1) AS VALUES(1)",
      ]) {
        parseOk(source);
      }
    });
  });
}
