import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('row constructor', () {
    test('two items in a select list', () {
      final expression = onlyExpression('SELECT (1, 2)');
      expect(expression, isA<SqlRowConstructor>());
      final row = expression as SqlRowConstructor;
      expect(row.items, hasLength(2));
      expect(row.items[0], isA<SqlNumber>());
      expect(row.items[1], isA<SqlNumber>());
    });

    test('three items', () {
      final row = onlyExpression('SELECT (a, b, c)') as SqlRowConstructor;
      expect(row.items.map((item) => (item as SqlColumn).name.joined), [
        'a',
        'b',
        'c',
      ]);
    });

    test('item aliases parse but are dropped', () {
      final row = onlyExpression('SELECT (1 AS a, 2 b)') as SqlRowConstructor;
      expect(row.items, hasLength(2));
      expect(row.items.every((item) => item is SqlNumber), isTrue);
      expect(row.toString(), isNot(contains('AS')));
    });

    test('a one-item parenthesis is not a row constructor', () {
      expect(onlyExpression('SELECT (a)'), isA<SqlColumn>());
      expect(onlyExpression('SELECT (1 + 2)'), isA<SqlBinary>());
    });

    test('an empty parenthesis rejects', () {
      expectRejected('SELECT ()');
    });

    test('a parenthesised identifier list with an arrow stays a lambda', () {
      final expression = onlyExpression('SELECT (x, y) -> x + y');
      expect(expression, isA<SqlLambda>());
      expect((expression as SqlLambda).parameters, ['x', 'y']);
    });

    test('a two-column parenthesis without an arrow is a row constructor', () {
      expect(onlyExpression('SELECT (x, y)'), isA<SqlRowConstructor>());
    });

    test('a column list with an arrow is still a lambda', () {
      final expression = onlyExpression('SELECT (a, b) -> a + b');
      expect(expression, isA<SqlLambda>());
    });

    test('a function argument', () {
      final call = onlyExpression('SELECT f(1, (2, 3))') as SqlFunctionCall;
      expect(call.arguments, hasLength(2));
      expect(call.arguments[1], isA<SqlRowConstructor>());
    });

    test('an inline-table row', () {
      final body = parseOk('VALUES ((1, 2))').ast!.body;
      final inline = body as SqlInlineTableQuery;
      expect(inline.rows, hasLength(1));
      expect(inline.rows.single.single, isA<SqlRowConstructor>());
    });

    test('an IN list', () {
      final expression =
          parseOk(
                'SELECT * FROM t WHERE a IN ((1, 2), (3, 4))',
              ).ast!.select.where!
              as SqlIn;
      expect(expression.values, hasLength(2));
      expect(
        expression.values.every((value) => value is SqlRowConstructor),
        isTrue,
      );
    });

    test('a pivot value', () {
      final relation =
          parseOk(
                'SELECT * FROM t PIVOT (sum(a) FOR b IN ((1, 2)))',
              ).ast!.select.from!.relations.single
              as SqlPivotRelation;
      expect(relation.pivot.values.single.expression, isA<SqlRowConstructor>());
    });

    test('a lambda body', () {
      final call = onlyExpression('SELECT transform(a, x -> (x, 1))');
      final lambda = (call as SqlFunctionCall).arguments.last as SqlLambda;
      expect(lambda.body, isA<SqlRowConstructor>());
    });

    test('a CASE result', () {
      final expression = onlyExpression(
        'SELECT CASE WHEN a THEN (1, 2) ELSE (3, 4) END',
      );
      final caseExpression = expression as SqlCase;
      expect(caseExpression.branches.single.result, isA<SqlRowConstructor>());
      expect(caseExpression.otherwise, isA<SqlRowConstructor>());
    });

    test('a subquery select list', () {
      final subquery =
          parseOk(
                'SELECT * FROM (SELECT (1, 2)) t',
              ).ast!.select.from!.relations.single
              as SqlSubquery;
      final select = subquery.query.body as SqlSelect;
      final item = select.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlRowConstructor>());
    });

    test('nested row constructors', () {
      final outer = onlyExpression('SELECT ((1, 2), 3)') as SqlRowConstructor;
      expect(outer.items[0], isA<SqlRowConstructor>());
      expect(outer.items[1], isA<SqlNumber>());
    });

    test('row constructors as comparison operands', () {
      final expression = onlyExpression('SELECT (1, 2) = (a, b)');
      final comparison = expression as SqlBinary;
      expect(comparison.operator, '=');
      expect(comparison.left, isA<SqlRowConstructor>());
      expect(comparison.right, isA<SqlRowConstructor>());
    });

    test('round-trips', () {
      const source = 'SELECT (1 AS a, 2 b), ((3, 4), 5)';
      expect(GreenNodeOps.toSource(parseOk(source).green), source);
    });
  });
}
