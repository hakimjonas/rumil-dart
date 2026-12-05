import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlFunctionCall callOf(String source) =>
    firstExpression(selectOf(parseOk(source))) as SqlFunctionCall;

void main() {
  group('multi-expression calls', () {
    test('count with two column arguments', () {
      final call = callOf('SELECT count(a, b)');
      expect(call.name.joined, 'count');
      expect(call.arguments, hasLength(2));
      expect(call.arguments.map((a) => (a as SqlColumn).name.joined), [
        'a',
        'b',
      ]);
      expect(call.star, isFalse);
      expect(call.distinct, isFalse);
    });

    test('count distinct with two column arguments', () {
      final call = callOf('SELECT count(DISTINCT a, b)');
      expect(call.distinct, isTrue);
      expect(call.star, isFalse);
      expect(call.arguments, hasLength(2));
    });

    test('a single star keeps the star form', () {
      for (final source in [
        'SELECT count(*)',
        'SELECT count(DISTINCT *)',
        'SELECT count(testData.*)',
      ]) {
        final call = callOf(source);
        expect(call.star, isTrue, reason: source);
        expect(call.arguments, isEmpty, reason: source);
      }
    });

    test('star arguments keep their place in a list', () {
      final call = callOf('SELECT count(testData.*, testData.*)');
      expect(call.star, isFalse);
      expect(call.arguments, hasLength(2));
      final stars = call.arguments.cast<SqlStar>();
      expect(stars.map((star) => star.qualifier!.joined), [
        'testData',
        'testData',
      ]);
    });

    test('a distinct list keeps the star arguments', () {
      final call = callOf('SELECT count(DISTINCT testData.*, testData.*)');
      expect(call.distinct, isTrue);
      expect(call.star, isFalse);
      expect(call.arguments, hasLength(2));
    });

    test('a nested multi-expression count', () {
      final outer = callOf('SELECT udf(count(a, b))');
      expect(outer.name.joined, 'udf');
      final inner = outer.arguments.single as SqlFunctionCall;
      expect(inner.arguments, hasLength(2));
    });
  });

  group('SELECT ALL and the all column', () {
    test('a comma makes all the first item', () {
      final select = selectOf(
        parseOk('SELECT all, city, count(*) FROM t GROUP BY all, city'),
      );
      expect(select.quantifier, SqlQuantifier.none);
      final first = select.items.first as SqlExpressionItem;
      expect((first.expression as SqlColumn).name.joined, 'all');
      expect(select.items, hasLength(3));
    });

    test('SELECT ALL keeps the quantifier', () {
      final select = selectOf(parseOk('SELECT ALL city FROM t'));
      expect(select.quantifier, SqlQuantifier.all);
      final item = select.items.single as SqlExpressionItem;
      expect((item.expression as SqlColumn).name.joined, 'city');
    });

    test('an uppercase ALL before a comma is also the item', () {
      final select = selectOf(parseOk('SELECT ALL, city FROM t'));
      expect(select.quantifier, SqlQuantifier.none);
      final first = select.items.first as SqlExpressionItem;
      expect((first.expression as SqlColumn).name.joined, 'ALL');
    });

    test('DISTINCT followed by all keeps both', () {
      final select = selectOf(parseOk('SELECT DISTINCT all, city FROM t'));
      expect(select.quantifier, SqlQuantifier.distinct);
      final first = select.items.first as SqlExpressionItem;
      expect((first.expression as SqlColumn).name.joined, 'all');
    });

    test('SELECT all alone still rejects', () {
      expectRejected('SELECT all');
    });

    test('SELECT all FROM t parses', () {
      parseOk('SELECT all FROM t');
    });
  });
}
