import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlUse useOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlUse>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlUse;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('USE', () {
    test('a plain name', () {
      final use = useOf('USE mydb1');
      expect(use.kind, SqlUseKind.none);
      expect(use.name.joined, 'mydb1');
    });

    test('lower case', () {
      expect(useOf('use default').name.joined, 'default');
    });

    test('a dotted name', () {
      final use = useOf('USE spark_catalog.default');
      expect(use.kind, SqlUseKind.none);
      expect(use.name.parts, ['spark_catalog', 'default']);
    });

    test('an identifier-lite name', () {
      final use = useOf("USE IDENTIFIER('id' || 'ent')");
      expect(use.kind, SqlUseKind.none);
      expect(use.name.joined, "'id' || 'ent'");
    });

    test('a schema namespace', () {
      final use = useOf('USE SCHEMA s');
      expect(use.kind, SqlUseKind.schema);
      expect(use.name.joined, 's');
    });

    test('a backticked schema namespace name', () {
      final use = useOf('USE SCHEMA `not_exist`');
      expect(use.kind, SqlUseKind.schema);
      expect(use.name.joined, 'not_exist');
    });

    test('a schema namespace with an identifier-lite name', () {
      final use = useOf("USE SCHEMA IDENTIFIER('id' || 'ent')");
      expect(use.kind, SqlUseKind.schema);
      expect(use.name.joined, "'id' || 'ent'");
    });

    test('database and namespace variants', () {
      expect(useOf('USE DATABASE db').kind, SqlUseKind.database);
      expect(useOf('USE NAMESPACE ns').kind, SqlUseKind.namespace);
    });

    test('a name that is also a namespace word', () {
      final use = useOf('USE schema');
      expect(use.kind, SqlUseKind.none);
      expect(use.name.joined, 'schema');
      expect(useOf('USE database').name.joined, 'database');
    });

    test('rejects a double-quoted namespace name', () {
      expectNotSuccess('USE SCHEMA "not_exist"');
    });

    test('rejects a missing name', () {
      expectNotSuccess('USE');
    });

    test('rejects the unlisted USE CATALOG form', () {
      expectNotSuccess('USE CATALOG spark_catalog');
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DECLARE a STRING').metadata, isA<SqlDeclare>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(useOf('USE db').name.joined, 'db');
    });
  });
}
