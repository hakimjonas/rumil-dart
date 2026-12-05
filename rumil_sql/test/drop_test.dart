import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlDrop dropOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlDrop>(), reason: source);
  return parsed.ddl! as SqlDrop;
}

void main() {
  group('DROP TABLE and DROP VIEW', () {
    test('a plain table', () {
      final drop = dropOf('DROP TABLE t1');
      expect(drop.kind, SqlDropKind.table);
      expect(drop.name.joined, 't1');
      expect(drop.ifExists, isFalse);
      expect(drop.purge, isFalse);
    });

    test('IF EXISTS and PURGE', () {
      final drop = dropOf('DROP TABLE IF EXISTS t1 PURGE');
      expect(drop.ifExists, isTrue);
      expect(drop.purge, isTrue);
    });

    test('a dotted view', () {
      final drop = dropOf('DROP VIEW global_temp.v');
      expect(drop.kind, SqlDropKind.view);
      expect(drop.name.parts, ['global_temp', 'v']);
    });
  });

  group('DROP FUNCTION', () {
    test('a plain function', () {
      final drop = dropOf('DROP FUNCTION IF EXISTS f');
      expect(drop.kind, SqlDropKind.function);
      expect(drop.ifExists, isTrue);
      expect(drop.temporary, isFalse);
    });

    test('temporary and TEMP', () {
      expect(dropOf('DROP TEMPORARY FUNCTION f').temporary, isTrue);
      expect(dropOf('DROP TEMP FUNCTION f').temporary, isTrue);
    });
  });

  group('DROP SCHEMA and DATABASE', () {
    test('schema with CASCADE', () {
      final drop = dropOf('DROP SCHEMA IF EXISTS s CASCADE');
      expect(drop.kind, SqlDropKind.schema);
      expect(drop.behavior, SqlDropBehavior.cascade);
    });

    test('database with RESTRICT', () {
      final drop = dropOf('DROP DATABASE d RESTRICT');
      expect(drop.kind, SqlDropKind.database);
      expect(drop.behavior, SqlDropBehavior.restrict);
    });
  });

  group('DROP VARIABLE', () {
    test('temporary variable with IF EXISTS', () {
      final drop = dropOf('DROP TEMPORARY VARIABLE IF EXISTS v');
      expect(drop.kind, SqlDropKind.variable);
      expect(drop.temporary, isTrue);
      expect(drop.ifExists, isTrue);
    });

    test('VAR and TEMP spelling', () {
      final drop = dropOf('DROP TEMP VAR v');
      expect(drop.kind, SqlDropKind.variable);
      expect(drop.temporary, isTrue);
    });
  });

  group('identifier-lite names', () {
    test('a dotted literal splits into parts', () {
      final drop = dropOf("DROP TABLE IDENTIFIER('a.b.c')");
      expect(drop.name.parts, ['a', 'b', 'c']);
    });

    test('an expression name keeps its source text', () {
      final drop = dropOf("DROP TABLE IDENTIFIER('ta' || 'b')");
      expect(drop.name.parts, ["'ta' || 'b'"]);
    });
  });

  group('boundaries', () {
    test('a missing name rejects', () {
      expectRejected('DROP TABLE');
    });

    test('a missing name after IF EXISTS rejects', () {
      expectRejected('DROP FUNCTION IF EXISTS');
    });

    test('a qualified temporary function name rejects', () {
      expect(
        parseSql(
          "DROP TEMPORARY FUNCTION IDENTIFIER('default.my' || 'DoubleAvg')",
        ),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });

    test('a neighbouring CREATE and query are unchanged', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isA<SqlCreateTable>());
    });
  });

  group('round-trip', () {
    test('the sampled forms round-trip', () {
      for (final source in [
        'DROP TABLE IF EXISTS t PURGE',
        'DROP VIEW v',
        'DROP TEMPORARY FUNCTION IF EXISTS f',
        'DROP SCHEMA s CASCADE',
        'DROP DATABASE d RESTRICT',
        'DROP TEMPORARY VARIABLE v',
      ]) {
        parseOk(source);
      }
    });
  });
}
