import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlDeclare declareOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlDeclare>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlDeclare;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('DECLARE', () {
    test('a plain typed declaration', () {
      final declare = declareOf('DECLARE sql_string STRING');
      expect(declare.orReplace, isFalse);
      expect(declare.variable, isFalse);
      expect(declare.names.single.joined, 'sql_string');
      expect(declare.type!.name, 'STRING');
      expect(declare.initializer, isNull);
    });

    test('a plain initializer declaration', () {
      final declare = declareOf('DECLARE p = 10');
      expect(declare.type, isNull);
      expect(declare.initializer, isA<SqlNumber>());
    });

    test('OR REPLACE with and without the variable keyword', () {
      final bare = declareOf('DECLARE OR REPLACE testvarA INT');
      expect(bare.orReplace, isTrue);
      expect(bare.variable, isFalse);
      final keyword = declareOf('DECLARE OR REPLACE VARIABLE var1 DOUBLE');
      expect(keyword.orReplace, isTrue);
      expect(keyword.variable, isTrue);
    });

    test('lower case OR REPLACE is preserved', () {
      final declare = declareOf('declare or replace extend int = 5');
      expect(declare.orReplace, isTrue);
      expect(declare.names.single.joined, 'extend');
      expect(declare.type!.name, 'int');
      expect(declare.initializer, isA<SqlNumber>());
    });

    test('VARIABLE and VAR', () {
      expect(declareOf('DECLARE VARIABLE var1 INT').variable, isTrue);
      expect(declareOf('DECLARE VAR var1 INT').variable, isTrue);
    });

    test('a comma name list', () {
      final declare = declareOf('DECLARE VARIABLE var1, var2, var3 INT');
      expect(declare.names.map((name) => name.joined), [
        'var1',
        'var2',
        'var3',
      ]);
    });

    test('a comma name list with only an initializer', () {
      final declare = declareOf('DECLARE VARIABLE var7, var8, var9 DEFAULT 5');
      expect(declare.type, isNull);
      expect(declare.initializer, isA<SqlNumber>());
    });

    test('a type and a DEFAULT initializer', () {
      final declare = declareOf(
        'DECLARE OR REPLACE VARIABLE var1 INT DEFAULT 1',
      );
      expect(declare.type!.name, 'INT');
      expect(declare.initializer, isA<SqlNumber>());
    });

    test('an = initializer', () {
      final declare = declareOf("DECLARE OR REPLACE VARIABLE var1 = 'Hello'");
      expect(declare.type, isNull);
      expect((declare.initializer! as SqlString).value, 'Hello');
    });

    test('a complex type and a function initializer', () {
      final map = declareOf(
        'DECLARE OR REPLACE VARIABLE var1 MAP<string, double> '
        "DEFAULT MAP('Hello', 5.1)",
      );
      expect(map.type!.name, 'MAP');
      expect(map.initializer, isA<SqlFunctionCall>());
      final struct = declareOf(
        'DECLARE OR REPLACE VARIABLE session STRUCT<a INT> '
        "= NAMED_STRUCT('a', 1)",
      );
      expect(struct.names.single.joined, 'session');
      expect(struct.type!.name, 'STRUCT');
      expect(struct.type!.fields.single.name, 'a');
    });

    test('a scalar subquery initializer', () {
      final declare = declareOf(
        'DECLARE OR REPLACE VARIABLE var1 INT '
        'DEFAULT (SELECT c1 FROM VALUES(1) AS T(c1))',
      );
      expect(declare.initializer, isA<SqlScalarSubquery>());
    });

    test('an identifier-lite name', () {
      final declare = declareOf("DECLARE IDENTIFIER('my_var') = 'value'");
      expect(declare.names.single.joined, 'my_var');
    });

    test('a dotted name', () {
      final declare = declareOf(
        'DECLARE OR REPLACE VARIABLE session.var1 INT DEFAULT 1',
      );
      expect(declare.names.single.joined, 'session.var1');
    });

    test('a variable named var is a name', () {
      final declare = declareOf("DECLARE var = 'sometable'");
      expect(declare.variable, isFalse);
      expect(declare.names.single.joined, 'var');
      expect(declare.initializer, isA<SqlString>());
    });

    test('a name that is also a type word', () {
      final declare = declareOf('DECLARE OR REPLACE VARIABLE INT DEFAULT 5.0');
      expect(declare.names.single.joined, 'INT');
      expect(declare.type, isNull);
      expect(declare.initializer, isA<SqlNumber>());
    });

    test('NULL and CURRENT_DATABASE initializers', () {
      expect(
        declareOf(
          'DECLARE OR REPLACE VARIABLE var1 INT DEFAULT NULL',
        ).initializer,
        isA<SqlNull>(),
      );
      expect(
        declareOf(
          'DECLARE OR REPLACE VARIABLE var1 STRING DEFAULT CURRENT_DATABASE()',
        ).initializer,
        isA<SqlFunctionCall>(),
      );
    });

    test('rejects a declaration with no type or initializer', () {
      expectNotSuccess('DECLARE var1');
    });

    test('rejects IF NOT EXISTS', () {
      expectNotSuccess('DECLARE VARIABLE IF NOT EXISTS var1 INT');
    });

    test('parses the cursor form', () {
      final metadata = parseOk('DECLARE c1 CURSOR FOR SELECT 1').metadata;
      expect(metadata, isA<SqlExtraStatement>());
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(declareOf('DECLARE a STRING').names.single.joined, 'a');
    });
  });
}
