import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlCreateFunction functionOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ddl, isA<SqlCreateFunction>(), reason: source);
  return parsed.ddl! as SqlCreateFunction;
}

void main() {
  group('AS class', () {
    test('the class name and no body', () {
      final function = functionOf(
        'CREATE FUNCTION myDoubleAvg AS '
        "'test.org.apache.spark.sql.MyDoubleAvg'",
      );
      expect(function.className, 'test.org.apache.spark.sql.MyDoubleAvg');
      expect(function.temporary, isFalse);
      expect(function.body, isNull);
      expect(function.parameters, isEmpty);
    });

    test('a USING resource', () {
      final function = functionOf(
        "CREATE FUNCTION f AS 'pkg.Class' USING JAR '/tmp/f.jar'",
      );
      expect(function.resources.single.kind, 'JAR');
      expect(function.resources.single.path, '/tmp/f.jar');
    });

    test('TEMPORARY and an identifier-lite name', () {
      final function = functionOf(
        "CREATE TEMPORARY FUNCTION IDENTIFIER('my' || 'DoubleAvg') AS "
        "'test.org.apache.spark.sql.MyDoubleAvg'",
      );
      expect(function.temporary, isTrue);
      expect(function.name.joined, "'my' || 'DoubleAvg'");
    });
  });

  group('SQL UDF', () {
    test('parameters, scalar return, expression body', () {
      final function = functionOf(
        'CREATE FUNCTION f(a INT, b STRING) RETURNS STRING RETURN b',
      );
      expect(function.parameters.map((parameter) => parameter.name), [
        'a',
        'b',
      ]);
      expect((function.returns! as SqlFunctionTypeReturn).type.name, 'STRING');
      expect(function.body, isA<SqlFunctionExpressionBody>());
    });

    test('RETURNS TABLE with columns', () {
      final function = functionOf(
        'CREATE FUNCTION f() RETURNS TABLE(a INT, b INT) '
        'RETURN SELECT 1, 2',
      );
      final returns = function.returns! as SqlFunctionTableReturn;
      expect(returns.inferred, isFalse);
      expect(returns.columns.map((column) => column.name), ['a', 'b']);
      expect(function.body, isA<SqlFunctionQueryBody>());
    });

    test('RETURNS TABLE without a column list infers the schema', () {
      final function = functionOf(
        'CREATE FUNCTION f() RETURNS TABLE RETURN SELECT 1 AS id',
      );
      final returns = function.returns! as SqlFunctionTableReturn;
      expect(returns.inferred, isTrue);
      expect(returns.columns, isEmpty);
    });

    test('a DEFAULT parameter and a parameter COMMENT', () {
      final function = functionOf(
        'CREATE OR REPLACE FUNCTION f(a INT DEFAULT 10, '
        "b STRING COMMENT 'x') RETURNS INT RETURN a",
      );
      expect(function.orReplace, isTrue);
      expect(function.parameters.first.defaultExpression, isA<SqlNumber>());
      expect(function.parameters.last.comment, 'x');
    });

    test('routine characteristics', () {
      final function = functionOf(
        'CREATE FUNCTION f(a INT) RETURNS INT '
        'LANGUAGE SQL DETERMINISTIC CONTAINS SQL READS SQL DATA '
        "SQL SECURITY INVOKER COMMENT 'c' RETURN a",
      );
      expect(
        function.characteristics.map((characteristic) => characteristic.kind),
        [
          SqlRoutineCharacteristicKind.language,
          SqlRoutineCharacteristicKind.deterministic,
          SqlRoutineCharacteristicKind.containsSql,
          SqlRoutineCharacteristicKind.readsSqlData,
          SqlRoutineCharacteristicKind.securityInvoker,
          SqlRoutineCharacteristicKind.comment,
        ],
      );
    });

    test('SPECIFIC, CALLED ON NULL INPUT, and SQL SECURITY DEFINER', () {
      final function = functionOf(
        'CREATE FUNCTION f(a INT) RETURNS INT '
        'SPECIFIC my_specific CALLED ON NULL INPUT '
        'SQL SECURITY DEFINER RETURN a',
      );
      expect(
        function.characteristics.map((characteristic) => characteristic.kind),
        [
          SqlRoutineCharacteristicKind.specific,
          SqlRoutineCharacteristicKind.calledOnNullInput,
          SqlRoutineCharacteristicKind.securityDefiner,
        ],
      );
      expect(function.characteristics.first.value, 'my_specific');
    });

    test('a dotted non-temporary name', () {
      final function = functionOf(
        'CREATE FUNCTION sql_path_routines.pick() RETURNS INT RETURN 7',
      );
      expect(function.name.parts, ['sql_path_routines', 'pick']);
    });

    test('TEMP and a query body', () {
      final function = functionOf(
        'CREATE OR REPLACE TEMP FUNCTION f(a INT) RETURNS INT '
        'RETURN (SELECT a)',
      );
      expect(function.temporary, isTrue);
      expect(function.body, isA<SqlFunctionQueryBody>());
    });
  });

  group('boundaries', () {
    test('a dotted temporary function name rejects', () {
      expect(
        parseSql('CREATE TEMPORARY FUNCTION db.f(a INT) RETURNS INT RETURN a'),
        isNot(isA<Success<ParseError, SqlParsed>>()),
      );
    });

    test('a missing parameter type rejects', () {
      expectRejected('CREATE FUNCTION f(a) RETURNS INT RETURN a');
    });

    test('neighbouring DROP, CREATE, and query are unchanged', () {
      expect(parseOk('DROP FUNCTION f').ddl, isA<SqlDrop>());
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isA<SqlCreateTable>());
      expect(parseOk('SELECT 1').ast, isNotNull);
    });
  });

  group('round-trip', () {
    test('the sampled forms round-trip', () {
      for (final source in [
        "CREATE FUNCTION f AS 'pkg.Class'",
        'CREATE FUNCTION f(a INT) RETURNS INT RETURN a',
        'CREATE FUNCTION f(a INT) RETURNS TABLE(a INT) RETURN SELECT a',
        'CREATE FUNCTION f(a INT DEFAULT 1) RETURNS INT RETURN a',
        'CREATE FUNCTION f(a INT) RETURNS INT CONTAINS SQL RETURN a',
      ]) {
        parseOk(source);
      }
    });
  });
}
