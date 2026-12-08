import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('LIKE and ILIKE', () {
    test('plain LIKE with a decoded string pattern', () {
      final like = onlyExpression("SELECT a LIKE 'x%'") as SqlLike;
      expect(like.operand, isA<SqlColumn>());
      expect(like.pattern, isA<SqlString>());
      expect((like.pattern as SqlString).value, 'x%');
      expect(like.caseInsensitive, isFalse);
      expect(like.escape, isNull);
      expect(like.negated, isFalse);
    });

    test('plain ILIKE', () {
      final like = onlyExpression("SELECT a ILIKE 'x%'") as SqlLike;
      expect(like.caseInsensitive, isTrue);
      expect(like.negated, isFalse);
    });

    test('negated LIKE and ILIKE', () {
      expect(
        (onlyExpression("SELECT a NOT LIKE 'x'") as SqlLike).negated,
        isTrue,
      );
      expect(
        (onlyExpression("SELECT a NOT ILIKE 'x'") as SqlLike).negated,
        isTrue,
      );
    });

    test('a non-literal pattern is a value expression', () {
      final pattern = (onlyExpression('SELECT a LIKE b') as SqlLike).pattern;
      expect(pattern, isA<SqlColumn>());

      final concatenation =
          (onlyExpression("SELECT a LIKE b || 'x'") as SqlLike).pattern;
      expect(concatenation, isA<SqlBinary>());
      expect((concatenation as SqlBinary).operator, '||');
    });

    test('ESCAPE keeps the decoded single character', () {
      final escapes = {'#': '#', '!': '!', r'\\': r'\'};
      escapes.forEach((literal, decoded) {
        final like =
            onlyExpression("SELECT a LIKE 'x' ESCAPE '$literal'") as SqlLike;
        expect(like.escape, decoded, reason: literal);
      });
    });

    test('ESCAPE applies to ILIKE and to a negated form', () {
      final ilike = onlyExpression("SELECT a ILIKE 'x' ESCAPE '!'") as SqlLike;
      expect(ilike.caseInsensitive, isTrue);
      expect(ilike.escape, '!');
      final negated =
          onlyExpression("SELECT a NOT LIKE 'x' ESCAPE '#'") as SqlLike;
      expect(negated.negated, isTrue);
      expect(negated.escape, '#');
    });

    test('a multi-character or empty ESCAPE rejects', () {
      expectRejected("SELECT a LIKE 'x' ESCAPE '##'");
      expectRejected("SELECT a LIKE 'x' ESCAPE ''");
      expectRejected("SELECT a NOT LIKE 'x' ESCAPE '\"/'");
    });
  });

  group('quantified LIKE and ILIKE', () {
    test('ALL with a value list', () {
      final quantified =
          onlyExpression("SELECT a LIKE ALL ('x', 'y')") as SqlQuantifiedLike;
      expect(quantified.quantifier, SqlQuantifier.all);
      expect(quantified.caseInsensitive, isFalse);
      expect(quantified.values, hasLength(2));
      expect(quantified.negated, isFalse);
    });

    test('ANY and SOME', () {
      final any =
          onlyExpression("SELECT a ILIKE ANY ('x')") as SqlQuantifiedLike;
      expect(any.quantifier, SqlQuantifier.any);
      expect(any.caseInsensitive, isTrue);
      final some =
          onlyExpression("SELECT a LIKE SOME ('x', 'y')") as SqlQuantifiedLike;
      expect(some.quantifier, SqlQuantifier.some);
    });

    test('negated quantified ILIKE', () {
      final quantified =
          onlyExpression("SELECT a NOT ILIKE ANY ('x')") as SqlQuantifiedLike;
      expect(quantified.negated, isTrue);
      expect(quantified.quantifier, SqlQuantifier.any);
    });

    test('empty quantified lists reject', () {
      // Spark's AstBuilder rejects both empty forms even though the grammar
      // admits them; the corpus labels them as parser rejections.
      expectRejected('SELECT a LIKE ALL ()');
      expectRejected('SELECT a LIKE ANY ()');
    });

    test('a column named all stays a pattern', () {
      final like = onlyExpression('SELECT a LIKE all') as SqlLike;
      expect((like.pattern as SqlColumn).name.joined, 'all');
    });

    test('a function call after all is the quantified form', () {
      final quantified =
          onlyExpression('SELECT a LIKE all (b)') as SqlQuantifiedLike;
      expect(quantified.quantifier, SqlQuantifier.all);
      expect(quantified.values.single, isA<SqlColumn>());
    });
  });

  group('RLIKE', () {
    test('plain and negated', () {
      final rlike = onlyExpression("SELECT a RLIKE '^x'") as SqlRlike;
      expect((rlike.pattern as SqlString).value, '^x');
      expect(rlike.negated, isFalse);
      final negated = onlyExpression("SELECT a NOT RLIKE '^x'") as SqlRlike;
      expect(negated.negated, isTrue);
    });

    test('a non-literal pattern', () {
      final rlike = onlyExpression('SELECT a RLIKE b') as SqlRlike;
      expect(rlike.pattern, isA<SqlColumn>());
    });

    test('rlike() stays a function call', () {
      final call = onlyExpression("SELECT rlike(a, '^x')") as SqlFunctionCall;
      expect(call.name.joined, 'rlike');
    });
  });

  group('IS boolean', () {
    test('all six forms', () {
      final cases = {
        'SELECT a IS TRUE': (SqlBooleanValue.trueValue, false),
        'SELECT a IS NOT TRUE': (SqlBooleanValue.trueValue, true),
        'SELECT a IS FALSE': (SqlBooleanValue.falseValue, false),
        'SELECT a IS NOT FALSE': (SqlBooleanValue.falseValue, true),
        'SELECT a IS UNKNOWN': (SqlBooleanValue.unknown, false),
        'SELECT a IS NOT UNKNOWN': (SqlBooleanValue.unknown, true),
      };
      cases.forEach((source, expected) {
        final isBoolean = onlyExpression(source) as SqlIsBoolean;
        expect(isBoolean.value, expected.$1, reason: source);
        expect(isBoolean.negated, expected.$2, reason: source);
      });
    });
  });

  group('IS DISTINCT FROM', () {
    test('plain and negated', () {
      final distinct =
          onlyExpression('SELECT a IS DISTINCT FROM b') as SqlIsDistinctFrom;
      expect(distinct.operand, isA<SqlColumn>());
      expect(distinct.right, isA<SqlColumn>());
      expect(distinct.negated, isFalse);
      final negated =
          onlyExpression('SELECT a IS NOT DISTINCT FROM b')
              as SqlIsDistinctFrom;
      expect(negated.negated, isTrue);
    });

    test('the comparison binds first', () {
      final distinct =
          onlyExpression('SELECT a = b IS NOT DISTINCT FROM c')
              as SqlIsDistinctFrom;
      expect(distinct.operand, isA<SqlBinary>());
      expect((distinct.operand as SqlBinary).operator, '=');
      expect(distinct.right, isA<SqlColumn>());
    });

    test('in WHERE, HAVING, and a select item', () {
      final where =
          parseOk(
                'SELECT a FROM t WHERE a IS DISTINCT FROM b',
              ).ast!.select.where!
              as SqlIsDistinctFrom;
      expect(where.negated, isFalse);

      final having =
          parseOk(
                'SELECT a FROM t GROUP BY a HAVING a IS NOT DISTINCT FROM b',
              ).ast!.select.having!
              as SqlIsDistinctFrom;
      expect(having.negated, isTrue);

      final item =
          (parseOk('SELECT a IS DISTINCT FROM b').ast!.select.items.single
                  as SqlExpressionItem)
              .expression;
      expect(item, isA<SqlIsDistinctFrom>());
    });
  });

  group('IN lists', () {
    test('the empty list rejects', () {
      expectRejected('SELECT a IN ()');
      expectRejected('SELECT a NOT IN ()');
    });

    test('a non-empty list keeps its values', () {
      final sqlIn = onlyExpression('SELECT a IN (1, 2)') as SqlIn;
      expect(sqlIn.values, hasLength(2));
    });
  });

  group('prefix bang', () {
    test('!true is a NOT unary', () {
      final unary = onlyExpression('SELECT ! true') as SqlUnary;
      expect(unary.operator, '!');
      expect(unary.operand, isA<SqlBoolean>());
    });

    test('!column in a select item and WHERE', () {
      final item = onlyExpression('SELECT !b FROM t') as SqlUnary;
      expect(item.operator, '!');
      final where =
          parseOk('SELECT * FROM t WHERE !b').ast!.select.where! as SqlUnary;
      expect(where.operator, '!');
      expect((where.operand as SqlColumn).name.joined, 'b');
    });

    test('the bang binds the boolean expression', () {
      final unary = onlyExpression('SELECT !(a = b)') as SqlUnary;
      expect(unary.operand, isA<SqlBinary>());
    });

    test('!= is still the not-equal operator', () {
      final binary = onlyExpression('SELECT a != b') as SqlBinary;
      expect(binary.operator, '!=');
    });
  });

  group('infix bang rejections', () {
    test('the default configuration rejects every infix form', () {
      expectRejected('SELECT * FROM t WHERE a ! IN (1)');
      expectRejected('SELECT * FROM t WHERE a ! BETWEEN 0 AND 2');
      expectRejected("SELECT * FROM t WHERE a ! LIKE 'x'");
      expectRejected('SELECT * FROM t WHERE a IS ! NULL');
      expectRejected('SELECT * FROM t WHERE a IS ! TRUE');
    });
  });

  group('round-trip', () {
    test('the completed predicate forms', () {
      const source =
          "SELECT a ILIKE 'x%' ESCAPE '!', a LIKE ALL ('x', 'y'), "
          "b RLIKE '^x', c IS NOT DISTINCT FROM d, e IS NOT FALSE, "
          'f LIKE ANY (\'x\'), g IN (1)';
      final parsed = parseOk(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
    });
  });
}
