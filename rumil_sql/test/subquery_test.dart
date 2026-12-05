import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExpression whereOf(String source) => parseOk(source).ast!.select.where!;

SqlExpression itemOf(String source) =>
    firstExpression(selectOf(parseOk(source)));

void main() {
  group('EXISTS', () {
    test('EXISTS in WHERE lowers to SqlExists', () {
      final node = whereOf('SELECT * FROM t WHERE EXISTS (SELECT 1)');
      expect(node, isA<SqlExists>());
      expect((node as SqlExists).query.select.items, hasLength(1));
    });

    test('NOT EXISTS wraps the exists expression', () {
      final node = whereOf('SELECT * FROM t WHERE NOT EXISTS (SELECT 1)');
      expect(node, isA<SqlUnary>());
      expect((node as SqlUnary).operator, 'NOT');
      expect(node.operand, isA<SqlExists>());
    });

    test('EXISTS in a select item', () {
      expect(itemOf('SELECT EXISTS (SELECT 1)'), isA<SqlExists>());
    });

    test('EXISTS in HAVING', () {
      final having =
          parseOk(
            'SELECT a FROM t GROUP BY a HAVING EXISTS (SELECT 1)',
          ).ast!.select.having!;
      expect(having, isA<SqlExists>());
    });

    test('EXISTS in a join criterion', () {
      final statement =
          parseOk('SELECT * FROM t JOIN u ON EXISTS (SELECT 1)').ast!;
      final join = statement.select.from!.relations.single as SqlJoin;
      expect(join.criteria!.on, isA<SqlExists>());
    });

    test('EXISTS carries the subquery offset', () {
      final exists =
          whereOf('SELECT * FROM t WHERE EXISTS (SELECT 1 OFFSET 2)')
              as SqlExists;
      expect((exists.query.offset!.expression as SqlNumber).raw, '2');
    });
  });

  group('IN', () {
    test('IN a subquery lowers to SqlInSubquery', () {
      final node =
          whereOf('SELECT * FROM t WHERE a IN (SELECT b FROM t)')
              as SqlInSubquery;
      expect(node.operand, isA<SqlColumn>());
      expect(node.query.select.items, hasLength(1));
      expect(node.negated, isFalse);
    });

    test('NOT IN a subquery is negated', () {
      final node =
          whereOf('SELECT * FROM t WHERE a NOT IN (SELECT b FROM t)')
              as SqlInSubquery;
      expect(node.negated, isTrue);
    });

    test('IN a list keeps SqlIn', () {
      final node = whereOf('SELECT * FROM t WHERE a IN (1, 2)') as SqlIn;
      expect(node.values, hasLength(2));
      expect(node.negated, isFalse);
    });

    test('a column named select stays an expression list', () {
      final node = whereOf('SELECT * FROM t WHERE a IN (select)') as SqlIn;
      expect(node.values.single, isA<SqlColumn>());
      expect((node.values.single as SqlColumn).name.joined, 'select');
    });

    test('a subquery may contain a join', () {
      final node =
          whereOf(
                'SELECT * FROM t WHERE a IN '
                '(SELECT b FROM u JOIN v ON u.x = v.x)',
              )
              as SqlInSubquery;
      expect(node.query.select.from!.relations.single, isA<SqlJoin>());
    });

    test('a subquery may contain an inline table', () {
      final node =
          whereOf(
                'SELECT * FROM t WHERE a IN '
                '(SELECT x FROM VALUES (1) AS v(x))',
              )
              as SqlInSubquery;
      expect(node.query.select.from!.relations.single, isA<SqlInlineTable>());
    });
  });

  group('scalar subqueries', () {
    test('a scalar subquery with an alias', () {
      final statement = parseOk('SELECT (SELECT max(x) FROM t) AS m').ast!;
      final item = statement.select.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlScalarSubquery>());
      expect(item.alias, 'm');
    });

    test('a scalar subquery as a comparison operand', () {
      final node =
          whereOf('SELECT * FROM t WHERE a > (SELECT max(x) FROM u)')
              as SqlBinary;
      expect(node.right, isA<SqlScalarSubquery>());
    });

    test('a scalar subquery in arithmetic', () {
      final node = itemOf('SELECT (SELECT 1) + 1') as SqlBinary;
      expect(node.left, isA<SqlScalarSubquery>());
      expect(node.right, isA<SqlNumber>());
    });

    test('a parenthesized expression is not a scalar subquery', () {
      final node = itemOf('SELECT (1 + 2)') as SqlBinary;
      expect(node.operator, '+');
    });

    test('a column named select in parentheses stays a column', () {
      final node = itemOf('SELECT (select)');
      expect(node, isA<SqlColumn>());
    });

    test('a scalar subquery carries the offset', () {
      final scalar = itemOf('SELECT (SELECT 1 OFFSET 3)') as SqlScalarSubquery;
      expect((scalar.query.offset!.expression as SqlNumber).raw, '3');
    });
  });

  group('correlated and nested', () {
    test('a correlated EXISTS', () {
      final node =
          whereOf(
                'SELECT * FROM t WHERE EXISTS '
                '(SELECT 1 FROM u WHERE u.x = t.x)',
              )
              as SqlExists;
      final predicate = node.query.select.where! as SqlBinary;
      expect((predicate.right as SqlColumn).name.joined, 't.x');
    });

    test('a nested EXISTS with IN', () {
      final node =
          whereOf(
                'SELECT * FROM t WHERE EXISTS '
                '(SELECT 1 FROM u WHERE u.x IN (SELECT x FROM v))',
              )
              as SqlExists;
      expect(node.query.select.where, isA<SqlInSubquery>());
    });
  });
}
