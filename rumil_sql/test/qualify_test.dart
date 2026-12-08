import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('QUALIFY conditions', () {
    test('a simple boolean condition', () {
      final select = selectOf(parseOk('SELECT a FROM t QUALIFY a = 1'));
      expect(select.qualify, isA<SqlBinary>());
    });

    test('a window function condition', () {
      final select = selectOf(
        parseOk(
          'SELECT city, car_model FROM dealer '
          'QUALIFY RANK() OVER (PARTITION BY car_model ORDER BY quantity) = 1',
        ),
      );
      final condition = select.qualify! as SqlBinary;
      expect(condition.left, isA<SqlFunctionCall>());
      expect((condition.left as SqlFunctionCall).window, isNotNull);
    });

    test('the select alias is kept unresolved in the condition', () {
      final select = selectOf(
        parseOk(
          'SELECT city, car_model, RANK() OVER (PARTITION BY car_model '
          'ORDER BY quantity) AS rank FROM dealer QUALIFY rank = 1',
        ),
      );
      expect((select.qualify! as SqlBinary).left, isA<SqlColumn>());
    });

    test('GROUP BY and HAVING before QUALIFY', () {
      final select = selectOf(
        parseOk(
          'SELECT a, SUM(b) AS total FROM testData2 GROUP BY a '
          'HAVING SUM(b) > 2 '
          'QUALIFY ROW_NUMBER() OVER (ORDER BY a DESC) = 1',
        ),
      );
      expect(select.groupBy, hasLength(1));
      expect(select.having, isNotNull);
      expect(select.qualify, isNotNull);
    });

    test('QUALIFY after a named WINDOW clause', () {
      final select = selectOf(
        parseOk(
          'SELECT a FROM t WINDOW w AS (ORDER BY a) QUALIFY ROW_NUMBER() OVER w = 1',
        ),
      );
      expect(select.windows, hasLength(1));
      expect(select.qualify, isNotNull);
    });

    test('QUALIFY inside a subquery', () {
      final select = selectOf(
        parseOk(
          'SELECT a, total FROM ('
          'SELECT a, SUM(b) AS total FROM testData2 GROUP BY a'
          ') t QUALIFY ROW_NUMBER() OVER (ORDER BY a) = 1 AND total > 1',
        ),
      );
      expect(select.qualify, isNotNull);
      expect(select.from!.relations.single, isA<SqlSubquery>());
    });
  });

  group('the seven statements', () {
    const statements = <String>[
      'SELECT city, car_model, RANK() OVER (PARTITION BY car_model '
          'ORDER BY quantity) AS rank FROM dealer QUALIFY rank = 1 '
          'ORDER BY car_model, city',
      'SELECT city, car_model FROM dealer '
          'QUALIFY RANK() OVER (PARTITION BY car_model ORDER BY quantity) = 1 '
          'ORDER BY car_model, city',
      'SELECT a, SUM(b) AS total FROM testData2 GROUP BY a '
          'HAVING SUM(b) > 2 '
          'QUALIFY ROW_NUMBER() OVER (ORDER BY a DESC) = 1',
      'SELECT a, SUM(b) AS total, '
          'ROW_NUMBER() OVER (ORDER BY a) AS rn FROM testData2 GROUP BY a '
          'QUALIFY total > 1 ORDER BY a',
      'SELECT a, total FROM ('
          'SELECT a, SUM(b) AS total FROM testData2 GROUP BY a'
          ') t QUALIFY ROW_NUMBER() OVER (ORDER BY a) = 1 AND total > 1',
      'SELECT a FROM testData2 QUALIFY a = 1',
      'SELECT a, RANK() OVER (ORDER BY b) AS rank FROM testData2 '
          'QUALIFY COUNT(1) > 1',
    ];
    for (final sql in statements) {
      test(sql, () {
        parseOk(sql);
      });
    }
  });

  group('FROM-first body', () {
    test('a select body carries QUALIFY', () {
      final body = parseOk('FROM t SELECT a QUALIFY a = 1').ast!.body;
      final statement = body as SqlFromStatement;
      final select = (statement.bodies.single as SqlFromSelectBody).select;
      expect(select.qualify, isA<SqlBinary>());
    });
  });

  group('rejections', () {
    test('QUALIFY without an expression', () {
      expectRejected('SELECT a FROM t QUALIFY');
      expectRejected('SELECT a FROM t QUALIFY ORDER BY a');
    });
  });

  group('queries without QUALIFY are unchanged', () {
    test('the AST field is null and toString omits it', () {
      final query = parseOk('SELECT a FROM t').ast!;
      expect(query.select.qualify, isNull);
      expect(query.toString(), isNot(contains('qualify')));
    });

    test('ORDER BY, LIMIT, and HAVING keep their positions', () {
      final query =
          parseOk('SELECT a FROM t HAVING a > 0 ORDER BY a LIMIT 1').ast!;
      expect(query.select.having, isNotNull);
      expect(query.select.qualify, isNull);
      expect(query.orderBy, hasLength(1));
      expect(query.limit, isA<SqlLimitExpression>());
    });
  });
}
