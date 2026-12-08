import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExpression expressionOf(String source) {
  final query = parseOk(source);
  final select = query.ast!.select;
  final item = select.items.single as SqlExpressionItem;
  return item.expression;
}

void main() {
  group('expression collate', () {
    test('binds to a column', () {
      final expression = expressionOf('SELECT a COLLATE utf8_lcase');
      expect(expression, isA<SqlCollate>());
      final collate = expression as SqlCollate;
      expect(collate.operand, isA<SqlColumn>());
      expect(collate.collation.joined, 'utf8_lcase');
    });

    test('binds to the right operand of an arithmetic expression', () {
      final expression = expressionOf('SELECT a + b COLLATE utf8_lcase');
      final binary = expression as SqlBinary;
      expect(binary.operator, '+');
      expect(binary.left, isA<SqlColumn>());
      expect(binary.right, isA<SqlCollate>());
      expect((binary.right as SqlCollate).collation.joined, 'utf8_lcase');
    });

    test('parentheses bind the whole arithmetic expression', () {
      final expression = expressionOf('SELECT (a + b) COLLATE utf8_lcase');
      final collate = expression as SqlCollate;
      expect(collate.operand, isA<SqlBinary>());
    });

    test('works in WHERE, GROUP BY, and ORDER BY', () {
      final where =
          parseOk("SELECT 1 WHERE a COLLATE utf8_lcase = 'x'").ast!.select.where
              as SqlBinary;
      expect(where.left, isA<SqlCollate>());

      final group =
          parseOk('SELECT a FROM t GROUP BY a COLLATE utf8_lcase').ast!.select;
      expect(
        (group.groupBy.single as SqlGroupingExpression).expression,
        isA<SqlCollate>(),
      );

      final order =
          parseOk('SELECT a FROM t ORDER BY a COLLATE utf8_lcase').ast!;
      expect(order.orderBy.single.expression, isA<SqlCollate>());
    });

    test('round-trips', () {
      const source = 'SELECT (a + b) COLLATE utf8_lcase FROM t';
      expect(GreenNodeOps.toSource(parseOk(source).green), source);
    });
  });

  group('type collate', () {
    test('STRING COLLATE name', () {
      final expression = expressionOf(
        'SELECT CAST(x AS STRING COLLATE utf8_lcase)',
      );
      final cast = expression as SqlCast;
      expect(cast.type.name, 'STRING');
      expect(cast.type.collation!.joined, 'utf8_lcase');
    });

    test('VARCHAR(length) COLLATE name', () {
      final expression = expressionOf(
        'SELECT CAST(x AS VARCHAR(10) COLLATE sr_ci_ai)',
      );
      final cast = expression as SqlCast;
      expect(cast.type.name, 'VARCHAR');
      expect(cast.type.parameters, [10]);
      expect(cast.type.collation!.joined, 'sr_ci_ai');
    });

    test('CHAR(length) COLLATE name', () {
      final expression = expressionOf(
        'SELECT CAST(x AS CHAR(10) COLLATE utf8_binary)',
      );
      final cast = expression as SqlCast;
      expect(cast.type.name, 'CHAR');
      expect(cast.type.collation!.joined, 'utf8_binary');
    });

    test('CHAR without a length still rejects', () {
      // Spark's DataTypeAstBuilder requires a length; the charter sample
      // `CAST(x AS CHAR COLLATE utf8_binary)` is a Spark rejection.
      expect(
        parseSql('SELECT CAST(x AS CHAR COLLATE utf8_binary)').isSuccess,
        isFalse,
      );
    });

    test('a non-string type rejects a collation', () {
      expect(parseSql('SELECT CAST(x AS INT COLLATE x)').isSuccess, isFalse);
    });

    test('the expression form is distinct from the type form', () {
      final expression = expressionOf(
        'SELECT CAST(x AS STRING) COLLATE utf8_lcase',
      );
      expect(expression, isA<SqlCollate>());
      final cast = (expression as SqlCollate).operand as SqlCast;
      expect(cast.type.collation, isNull);
    });
  });

  group('star EXCEPT', () {
    test('bare star with one excluded column', () {
      final select = parseOk('SELECT * EXCEPT (a) FROM t').ast!.select;
      final item = select.items.single as SqlStarItem;
      expect(item.qualifier, isNull);
      expect(item.excluded.map((name) => name.joined), ['a']);
    });

    test('bare star with several excluded columns', () {
      final select = parseOk('SELECT * EXCEPT (a, b) FROM t').ast!.select;
      final item = select.items.single as SqlStarItem;
      expect(item.excluded.map((name) => name.joined), ['a', 'b']);
    });

    test('qualified star', () {
      final select = parseOk('SELECT t.* EXCEPT (a) FROM t').ast!.select;
      final item = select.items.single as SqlStarItem;
      expect(item.qualifier!.joined, 't');
      expect(item.excluded.single.joined, 'a');
    });

    test('a set operation EXCEPT is unchanged', () {
      final query = parseOk('SELECT a EXCEPT SELECT b').ast!;
      final op = query.body as SqlSetOperation;
      expect(op.kind, SqlSetOperationKind.except);
    });

    test('star EXCEPT followed by a set-operation EXCEPT', () {
      final query = parseOk('SELECT * EXCEPT (a) EXCEPT SELECT 1').ast!;
      final op = query.body as SqlSetOperation;
      expect(op.kind, SqlSetOperationKind.except);
      final left = (op.left as SqlSelect).items.single as SqlStarItem;
      expect(left.excluded.single.joined, 'a');
    });

    test('star EXCEPT followed by a SELECT is a set operation', () {
      final query = parseOk('SELECT * EXCEPT SELECT 1').ast!;
      final op = query.body as SqlSetOperation;
      expect(op.kind, SqlSetOperationKind.except);
    });

    test('round-trips', () {
      const source = 'SELECT t.* EXCEPT (a, b) FROM t';
      expect(GreenNodeOps.toSource(parseOk(source).green), source);
    });
  });

  group('query class', () {
    test('TABLE, VALUES, and parenthesized queries are query', () {
      expect(classifyStatement('TABLE t'), SqlStatementClass.select);
      expect(classifyStatement('VALUES (1), (2)'), SqlStatementClass.select);
      expect(
        classifyStatement('(SELECT 1 UNION SELECT 2)'),
        SqlStatementClass.select,
      );
      expect(classifyStatement('(VALUES (1))'), SqlStatementClass.select);
    });

    test('a non-query parenthesis stays other', () {
      expect(classifyStatement('(1 + 2)'), SqlStatementClass.other);
      expect(classifyStatement('(a)'), SqlStatementClass.other);
    });
  });
}
