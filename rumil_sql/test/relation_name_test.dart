import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlRelation relationOf(String source) {
  final select = selectOf(parseOk(source));
  return select.from!.relations.single;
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

bool rejects(String source) =>
    parseSql(source) is! Success<ParseError, SqlParsed>;

void main() {
  group('relation names use the pinned identifier', () {
    test('strict-non-reserved words are table name parts', () {
      for (final source in [
        'SELECT * FROM a.join',
        'SELECT * FROM left',
        'SELECT * FROM join',
        'SELECT * FROM a.left',
        'SELECT * FROM a.on',
        'SELECT * FROM a.using',
        'SELECT * FROM a.inner',
        'SELECT * FROM a.b',
      ]) {
        expect(relationOf(source), isA<SqlTable>(), reason: source);
      }
      expect(tableOf('SELECT * FROM a.join').name.joined, 'a.join');
    });

    test('quoted and identifier-lite parts still parse', () {
      expect(tableOf('SELECT * FROM a.`join`').name.joined, 'a.join');
      expect(
        tableOf("SELECT * FROM a.IDENTIFIER('join')").name.joined,
        'a.join',
      );
    });

    test('strict-non-reserved words are stream source parts', () {
      expect(streamOf('SELECT * FROM STREAM a.join').source, isA<SqlTable>());
      expect(
        (streamOf('SELECT * FROM STREAM a.join').source as SqlTable)
            .name
            .joined,
        'a.join',
      );
      expect(
        (streamOf('SELECT * FROM STREAM JOIN').source as SqlTable).name.joined,
        'JOIN',
      );
      expect(
        (streamOf('SELECT * FROM STREAM left').source as SqlTable).name.joined,
        'left',
      );
    });

    test('the alias positions stay strict', () {
      expect(rejects('SELECT * FROM t AS join'), isTrue);
      expect(rejects('SELECT * FROM t AS left'), isTrue);
      expect(rejects('SELECT * FROM t join'), isTrue);
    });
  });

  group('stream/table continuation', () {
    test('stream JOIN t is the table stream joined to t', () {
      final relation = relationOf('SELECT * FROM stream JOIN t ON true');
      expect(relation, isA<SqlJoin>());
      final join = relation as SqlJoin;
      expect((join.left as SqlTable).name.joined, 'stream');
      expect((join.right as SqlTable).name.joined, 't');
      expect(join.criteria!.on, isA<SqlBoolean>());
    });

    test('STREAM JOIN at end is the stream of JOIN', () {
      final stream = streamOf('SELECT * FROM STREAM JOIN');
      expect((stream.source as SqlTable).name.joined, 'JOIN');
    });

    test('the stream forms keep their ASTs', () {
      final asStream = streamOf('SELECT * FROM stream AS s');
      expect((asStream.source as SqlTable).name.joined, 'AS');
      expect(asStream.source.alias!.name, 's');

      expect(
        (streamOf('SELECT * FROM stream t').source as SqlTable).name.joined,
        't',
      );

      final names = [
        'SELECT * FROM STREAM t',
        'SELECT * FROM STREAM (t)',
        'SELECT * FROM STREAM f()',
        'SELECT * FROM STREAM (f())',
      ];
      for (final source in names) {
        expect(relationOf(source), isA<SqlStreamRelation>(), reason: source);
      }
    });
  });

  group('other names are unchanged', () {
    test('DDL, DML, and USE accept the strict words', () {
      expect(parseOk('CREATE TABLE a.join (x INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO a.join SELECT 1').dml, isNotNull);
      expect(parseOk('USE a.join').metadata, isA<SqlUse>());
    });

    test('the expression cases stay accepted', () {
      expect(parseOk('SELECT left(a, 2) FROM t').ast, isNotNull);
      expect(parseOk('SELECT right(a, 2) FROM t').ast, isNotNull);
      expect(
        parseOk('SELECT 1 AS x |> drop outer.middle.inner').ast,
        isNotNull,
      );
    });
  });
}
