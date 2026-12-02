import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlType typeOf(String source) {
  final node = onlyExpression('SELECT CAST(x AS $source)');
  expect(node, isA<SqlCast>(), reason: source);
  return (node as SqlCast).type;
}

SqlType suffixTypeOf(String source) {
  final node = onlyExpression('SELECT x::$source');
  expect(node, isA<SqlCast>(), reason: source);
  return (node as SqlCast).type;
}

void main() {
  group('ARRAY', () {
    test('with an element type', () {
      final type = typeOf('ARRAY<INT>');
      expect(type.name, 'ARRAY');
      expect(type.elementType, const SqlType('INT'));
    });

    test('bare rejects', () {
      expectRejected('SELECT CAST(x AS ARRAY)');
    });

    test('a bare nested element type rejects', () {
      expectRejected('SELECT CAST(x AS ARRAY<ARRAY>)');
    });

    test('nested', () {
      final type = typeOf('ARRAY<ARRAY<STRING>>');
      expect(type.elementType!.elementType, const SqlType('STRING'));
    });

    test('case-insensitive', () {
      final type = typeOf('array<int>');
      expect(type.name, 'array');
      expect(type.elementType!.name, 'int');
    });
  });

  group('MAP', () {
    test('with key and value types', () {
      final type = typeOf('MAP<STRING, INT>');
      expect(type.name, 'MAP');
      expect(type.keyType, const SqlType('STRING'));
      expect(type.valueType, const SqlType('INT'));
    });

    test('bare rejects', () {
      expectRejected('SELECT CAST(x AS MAP)');
    });

    test('a bare nested value type rejects', () {
      expectRejected('SELECT CAST(x AS MAP<INT, STRUCT>)');
    });

    test('nested value', () {
      final type = typeOf('MAP<INT, ARRAY<DOUBLE>>');
      expect(type.valueType!.elementType, const SqlType('DOUBLE'));
    });
  });

  group('STRUCT', () {
    test('the only empty form is STRUCT<>', () {
      expect(typeOf('STRUCT<>').fields, isEmpty);
      expectRejected('SELECT CAST(x AS STRUCT)');
    });

    test('a bare nested STRUCT field type rejects', () {
      expectRejected('SELECT CAST(x AS STRUCT<a: STRUCT>)');
    });

    test('a field with and without a colon', () {
      final withColon = typeOf('STRUCT<a: INT>');
      final withoutColon = typeOf('STRUCT<a INT>');
      expect(withColon.fields.single.name, 'a');
      expect(withColon.fields.single.type, const SqlType('INT'));
      expect(withColon, withoutColon);
    });

    test('a nameless field rejects', () {
      expectRejected('SELECT CAST(x AS STRUCT<INT>)');
      expectRejected('SELECT CAST(x AS STRUCT<INT, STRING>)');
      expectRejected('SELECT CAST(x AS STRUCT<a: INT, STRING>)');
    });

    test('NOT NULL and COMMENT', () {
      final type = typeOf("STRUCT<a INT NOT NULL COMMENT 'test'>");
      final field = type.fields.single;
      expect(field.notNull, isTrue);
      expect(field.comment, 'test');
    });

    test('! NULL is NOT NULL', () {
      final field = typeOf('STRUCT<a: INT ! NULL>').fields.single;
      expect(field.notNull, isTrue);
      expect(field.name, 'a');
    });

    test('NULL and a bare NOT reject', () {
      expectRejected('SELECT CAST(x AS STRUCT<a: INT NULL>)');
      expectRejected('SELECT CAST(x AS STRUCT<a: INT NOT>)');
    });

    test('a comment before NOT NULL rejects', () {
      expectRejected("SELECT CAST(x AS STRUCT<a INT COMMENT 'test' NOT NULL>)");
    });

    test('a keyword field name', () {
      final type = typeOf('STRUCT<select INT>');
      expect(type.fields.single.name, 'select');
    });

    test('a backticked field name is decoded', () {
      final type = typeOf('STRUCT<`x+y`: INT>');
      expect(type.fields.single.name, 'x+y');
    });

    test('an IDENTIFIER literal field name is decoded', () {
      final type = typeOf("STRUCT<IDENTIFIER('f1'): INT>");
      expect(type.fields.single.name, 'f1');
      expect(type.fields.single.type, const SqlType('INT'));
    });

    test('a multi-part IDENTIFIER literal field name rejects', () {
      expectRejected("SELECT CAST(x AS STRUCT<IDENTIFIER('a.b'): INT>)");
    });

    test('several fields', () {
      final type = typeOf("STRUCT<a: INT, b: STRING NOT NULL COMMENT 'c'>");
      expect(type.fields, hasLength(2));
      expect(type.fields[0].name, 'a');
      expect(type.fields[1].name, 'b');
      expect(type.fields[1].notNull, isTrue);
      expect(type.fields[1].comment, 'c');
    });

    test('nested structs', () {
      final type = typeOf('STRUCT<a: STRUCT<b: ARRAY<MAP<INT, STRING>>>>');
      final inner = type.fields.single.type;
      expect(inner.name, 'STRUCT');
      expect(inner.fields.single.name, 'b');
      expect(inner.fields.single.type.elementType!.keyType!.name, 'INT');
    });
  });

  group('geospatial', () {
    test('GEOGRAPHY and GEOMETRY with ANY', () {
      final geography = typeOf('GEOGRAPHY(ANY)');
      expect(geography.name, 'GEOGRAPHY');
      expect(geography.anySrid, isTrue);
      expect(geography.srid, isNull);
      final geometry = typeOf('GEOMETRY(ANY)');
      expect(geometry.name, 'GEOMETRY');
      expect(geometry.anySrid, isTrue);
    });

    test('GEOGRAPHY and GEOMETRY with an SRID', () {
      expect(typeOf('GEOGRAPHY(4326)').srid, 4326);
      expect(typeOf('GEOMETRY(3857)').srid, 3857);
    });

    test('the cast-by-colon position', () {
      expect(suffixTypeOf('GEOGRAPHY(ANY)').anySrid, isTrue);
      expect(suffixTypeOf('GEOMETRY(4326)').srid, 4326);
    });
  });

  group('positions and equality', () {
    test('CAST and :: produce the same type', () {
      expect(suffixTypeOf('ARRAY<INT>'), typeOf('ARRAY<INT>'));
      expect(suffixTypeOf('STRUCT<a: INT>'), typeOf('STRUCT<a INT>'));
    });

    test('AST equality includes nested types and fields', () {
      expect(typeOf('ARRAY<INT>'), typeOf('ARRAY<INT>'));
      expect(typeOf('ARRAY<INT>'), isNot(typeOf('ARRAY<STRING>')));
      expect(
        typeOf("STRUCT<a INT COMMENT 'x'>"),
        isNot(typeOf('STRUCT<a INT>')),
      );
    });

    test('the existing primitive forms are unchanged', () {
      expect(typeOf('DECIMAL(10, 2)'), const SqlType('DECIMAL', [10, 2]));
      expect(typeOf('STRING'), const SqlType('STRING'));
      expect(
        typeOf('VARCHAR(10) COLLATE utf8_lcase'),
        const SqlType.extended(
          'VARCHAR',
          parameters: [10],
          collation: SqlName(['utf8_lcase']),
        ),
      );
      expect(
        typeOf('TIMESTAMP WITHOUT TIME ZONE'),
        const SqlType.extended('TIMESTAMP', timeZone: SqlTimeZone.without),
      );
    });
  });

  group('rejections', () {
    test('malformed complex types', () {
      expectRejected('SELECT CAST(x AS ARRAY<INT, STRING>)');
      expectRejected('SELECT CAST(x AS MAP<INT>)');
      expectRejected('SELECT CAST(x AS STRUCT<a:>)');
      expectRejected('SELECT CAST(x AS ARRAY<INT)');
      expectRejected('SELECT CAST(x AS GEOGRAPHY())');
      expectRejected('SELECT CAST(x AS GEOGRAPHY(foo))');
    });
  });

  group('round-trip', () {
    test('the complex type forms', () {
      const source =
          'SELECT CAST(x AS ARRAY<MAP<STRING, ARRAY<INT>>>), '
          "x::STRUCT<a: INT NOT NULL COMMENT 'c', b: ARRAY<STRUCT<c INT>>>, "
          'x::GEOGRAPHY(ANY)';
      final parsed = parseOk(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
    });

    test('the identifier-literal field name and ! NULL', () {
      const source =
          "SELECT CAST(x AS STRUCT<IDENTIFIER('f1'): INT, a: STRING ! NULL>)";
      final parsed = parseOk(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
    });
  });
}
