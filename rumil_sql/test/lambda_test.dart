import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlLambda lambdaOf(String source) => onlyExpression(source) as SqlLambda;

void main() {
  group('lambda forms', () {
    test('a single parameter binds the whole body', () {
      final lambda = lambdaOf('SELECT x -> x + 1');
      expect(lambda.parameters, ['x']);
      expect(lambda.body, isA<SqlBinary>());
      expect((lambda.body as SqlBinary).operator, '+');
    });

    test('two parameters', () {
      final lambda = lambdaOf('SELECT (x, y) -> x + y');
      expect(lambda.parameters, ['x', 'y']);
      expect(lambda.body, isA<SqlBinary>());
    });

    test('three parameters', () {
      final lambda = lambdaOf('SELECT (k, v1, v2) -> struct(k, v1, v2)');
      expect(lambda.parameters, ['k', 'v1', 'v2']);
      expect(lambda.body, isA<SqlFunctionCall>());
    });

    test('a nested lambda is the body of the outer one', () {
      final lambda = lambdaOf('SELECT x -> y -> x + y');
      expect(lambda.parameters, ['x']);
      expect(lambda.body, isA<SqlLambda>());
      final inner = lambda.body as SqlLambda;
      expect(inner.parameters, ['y']);
      expect(inner.body, isA<SqlBinary>());
    });

    test('the one-parameter parenthesised form rejects', () {
      expectRejected('SELECT (x) -> x');
    });

    test('duplicate parameters parse', () {
      final lambda = lambdaOf('SELECT (x, x) -> x');
      expect(lambda.parameters, ['x', 'x']);
    });
  });

  group('parameter identifiers', () {
    test('a backticked name keeps its content', () {
      expect(lambdaOf('SELECT `a.b` -> 1').parameters, ['a.b']);
    });

    test("IDENTIFIER('x') names the parameter", () {
      final call =
          onlyExpression("SELECT transform(a, IDENTIFIER('x') -> 1)")
              as SqlFunctionCall;
      expect((call.arguments.last as SqlLambda).parameters, ['x']);
    });

    test("IDENTIFIER('`a.b`') names one part", () {
      final call =
          onlyExpression("SELECT transform(a, IDENTIFIER('`a.b`') -> 1)")
              as SqlFunctionCall;
      expect((call.arguments.last as SqlLambda).parameters, ['a.b']);
    });

    test("IDENTIFIER('a.b') as a parameter rejects", () {
      expectRejected("SELECT transform(a, IDENTIFIER('a.b') -> 1)");
    });
  });

  group('expression positions', () {
    test('function argument', () {
      final call = onlyExpression('SELECT transform(a, x -> x + 1)');
      expect((call as SqlFunctionCall).arguments.last, isA<SqlLambda>());
    });

    test('VALUES element', () {
      final parsed = parseOk('SELECT * FROM VALUES (x -> x + 1)');
      final table = selectOf(parsed).from!.relations.single as SqlInlineTable;
      expect(table.rows.single.single, isA<SqlLambda>());
    });

    test('CASE result', () {
      final caseExpr = onlyExpression(
        'SELECT CASE WHEN a THEN x -> x + 1 ELSE x -> x END',
      );
      final sqlCase = caseExpr as SqlCase;
      expect(sqlCase.branches.single.result, isA<SqlLambda>());
      expect(sqlCase.otherwise, isA<SqlLambda>());
    });

    test('subquery expression', () {
      final subquery =
          onlyExpression('SELECT (SELECT transform(a, x -> x + 1) FROM t)')
              as SqlScalarSubquery;
      final inner = subquery.query.body as SqlSelect;
      final call =
          (inner.items.single as SqlExpressionItem).expression
              as SqlFunctionCall;
      expect(call.arguments.last, isA<SqlLambda>());
    });

    test('named-argument value', () {
      final call = onlyExpression('SELECT f(x => y -> y + 1)');
      final named = (call as SqlFunctionCall).arguments.single;
      expect(named, isA<SqlNamedArgument>());
      expect((named as SqlNamedArgument).value, isA<SqlLambda>());
    });

    test('WHERE and ORDER BY', () {
      final query =
          parseOk(
            'SELECT a FROM t WHERE exists(b, x -> x > 0) '
            'ORDER BY transform(b, x -> x + 1)',
          ).ast!;
      expect(query.select.where, isA<SqlFunctionCall>());
      expect(query.orderBy.single.expression, isA<SqlFunctionCall>());
    });

    test('a lambda may be parenthesised', () {
      final binary = onlyExpression('SELECT 1 + (x -> x + 1)');
      expect((binary as SqlBinary).right, isA<SqlLambda>());
    });
  });

  group('AST shapes', () {
    test('single parameter', () {
      expect(
        onlyExpression('SELECT x -> x + 1').toString(),
        'SqlLambda(x -> SqlBinary(SqlColumn(x) + SqlNumber(1)))',
      );
    });

    test('two parameters', () {
      expect(
        onlyExpression('SELECT (x, y) -> x').toString(),
        'SqlLambda(x, y -> SqlColumn(x))',
      );
    });

    test('named argument with a lambda value', () {
      expect(
        onlyExpression('SELECT f(x => y -> y)').toString(),
        'SqlFunctionCall(f, [SqlNamedArgument(x => SqlLambda(y -> SqlColumn(y)))])',
      );
    });
  });
}
