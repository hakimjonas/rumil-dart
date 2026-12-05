import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlQuery queryOf(String source) => parseOk(source).ast!;

SqlSetOperation setOp(SqlQuery query) => query.body as SqlSetOperation;

SqlSelect bodySelect(SqlQueryBody body) => body as SqlSelect;

void main() {
  group('set operation kinds', () {
    test('UNION defaults to DISTINCT', () {
      final op = setOp(queryOf('SELECT 1 UNION SELECT 2'));
      expect(op.kind, SqlSetOperationKind.union);
      expect(op.all, isFalse);
      expect(bodySelect(op.left).items, hasLength(1));
      expect(bodySelect(op.right).items, hasLength(1));
    });

    test('UNION ALL and UNION DISTINCT', () {
      expect(setOp(queryOf('SELECT 1 UNION ALL SELECT 2')).all, isTrue);
      expect(setOp(queryOf('SELECT 1 UNION DISTINCT SELECT 2')).all, isFalse);
    });

    test('INTERSECT and EXCEPT', () {
      expect(
        setOp(queryOf('SELECT 1 INTERSECT SELECT 2')).kind,
        SqlSetOperationKind.intersect,
      );
      expect(
        setOp(queryOf('SELECT 1 EXCEPT SELECT 2')).kind,
        SqlSetOperationKind.except,
      );
    });

    test('MINUS is the SETMINUS spelling and maps to EXCEPT', () {
      expect(
        setOp(queryOf('SELECT 1 MINUS SELECT 2')).kind,
        SqlSetOperationKind.except,
      );
    });

    test('SETMINUS is not a Spark spelling', () {
      expect(parseSql('SELECT 1 SETMINUS SELECT 2').isSuccess, isFalse);
    });

    test('ALL and DISTINCT are single quantifiers', () {
      expect(parseSql('SELECT 1 INTERSECT ALL SELECT 2').isSuccess, isTrue);
      expect(parseSql('SELECT 1 UNION DISTINCT SELECT 2').isSuccess, isTrue);
      expect(parseSql('SELECT 1 MINUS ALL SELECT 2').isSuccess, isTrue);
      expect(
        parseSql('SELECT 1 UNION ALL DISTINCT SELECT 2').isSuccess,
        isFalse,
      );
    });

    test('a missing operand is not a success', () {
      expect(parseSql('SELECT 1 UNION').isSuccess, isFalse);
      expect(parseSql('SELECT 1 UNION SELECT').isSuccess, isFalse);
    });

    test('TABLE and VALUES are set-operation operands', () {
      final op = setOp(queryOf('TABLE t UNION SELECT 1'));
      expect(op.left, isA<SqlTableQuery>());
      final inline = setOp(queryOf('VALUES (1) UNION VALUES (2)'));
      expect(inline.left, isA<SqlInlineTableQuery>());
    });
  });

  group('precedence and associativity', () {
    test('INTERSECT binds tighter than UNION', () {
      final op = setOp(queryOf('SELECT 1 UNION SELECT 2 INTERSECT SELECT 3'));
      expect(op.kind, SqlSetOperationKind.union);
      expect(op.left, isA<SqlSelect>());
      expect(op.right, isA<SqlSetOperation>());
      expect((op.right as SqlSetOperation).kind, SqlSetOperationKind.intersect);
    });

    test('parentheses override the default grouping', () {
      final op = setOp(queryOf('(SELECT 1 UNION SELECT 2) INTERSECT SELECT 3'));
      expect(op.kind, SqlSetOperationKind.intersect);
      expect(op.left, isA<SqlParenthesizedQuery>());
      final nested = (op.left as SqlParenthesizedQuery).query;
      expect((nested.body as SqlSetOperation).kind, SqlSetOperationKind.union);
      expect(op.right, isA<SqlSelect>());
    });

    test('the reversed grouping', () {
      final op = setOp(queryOf('SELECT 1 INTERSECT (SELECT 2 UNION SELECT 3)'));
      expect(op.kind, SqlSetOperationKind.intersect);
      expect(op.left, isA<SqlSelect>());
      expect(op.right, isA<SqlParenthesizedQuery>());
      final nested = (op.right as SqlParenthesizedQuery).query;
      expect((nested.body as SqlSetOperation).kind, SqlSetOperationKind.union);
    });

    test('UNION chains left-associatively', () {
      final op = setOp(queryOf('SELECT 1 UNION SELECT 2 UNION SELECT 3'));
      expect(op.kind, SqlSetOperationKind.union);
      expect(op.left, isA<SqlSetOperation>());
      expect((op.left as SqlSetOperation).kind, SqlSetOperationKind.union);
      expect(op.right, isA<SqlSelect>());
    });
  });

  group('query organization', () {
    test('ORDER BY and LIMIT apply to the whole set operation', () {
      final query = queryOf('SELECT 1 UNION SELECT 2 ORDER BY 1 LIMIT 2');
      expect(query.body, isA<SqlSetOperation>());
      expect(query.orderBy, hasLength(1));
      expect((query.limit! as SqlLimitExpression).expression, isA<SqlNumber>());
    });

    test('a parenthesized operand keeps its own organization', () {
      final query = queryOf('(SELECT 1 ORDER BY 1 LIMIT 2) UNION SELECT 3');
      final op = setOp(query);
      expect(op.left, isA<SqlParenthesizedQuery>());
      final nested = (op.left as SqlParenthesizedQuery).query;
      expect(nested.orderBy, hasLength(1));
      expect(nested.limit, isA<SqlLimitExpression>());
      expect(query.orderBy, isEmpty);
      expect(query.limit, isNull);
    });
  });

  group('query primaries', () {
    test('TABLE t', () {
      final query = queryOf('TABLE t');
      expect(query.body, isA<SqlTableQuery>());
      expect((query.body as SqlTableQuery).name.joined, 't');
    });

    test('VALUES rows', () {
      final query = queryOf('VALUES (1), (2)');
      final body = query.body as SqlInlineTableQuery;
      expect(body.rows, hasLength(2));
      expect(body.alias, isNull);
    });

    test('VALUES with an alias', () {
      final query = queryOf('VALUES (1), (2) AS t(x)');
      final body = query.body as SqlInlineTableQuery;
      expect(body.alias!.name, 't');
      expect(body.alias!.columns, ['x']);
    });
  });

  group('set operations in subqueries', () {
    test('FROM subquery', () {
      final query = queryOf('SELECT * FROM (SELECT 1 UNION SELECT 2) t');
      final select = query.body as SqlSelect;
      final subquery = select.from!.relations.single as SqlSubquery;
      expect(subquery.query.body, isA<SqlSetOperation>());
    });

    test('EXISTS', () {
      final query = queryOf('SELECT 1 WHERE EXISTS (SELECT 1 UNION SELECT 2)');
      final select = query.body as SqlSelect;
      final exists = select.where as SqlExists;
      expect(exists.query.body, isA<SqlSetOperation>());
    });

    test('IN subquery', () {
      final query = queryOf('SELECT 1 WHERE 1 IN (SELECT 1 UNION SELECT 2)');
      final select = query.body as SqlSelect;
      final inSubquery = select.where as SqlInSubquery;
      expect(inSubquery.query.body, isA<SqlSetOperation>());
    });

    test('scalar subquery', () {
      final query = queryOf('SELECT (SELECT 1 UNION SELECT 2)');
      final select = query.body as SqlSelect;
      final item = select.items.single as SqlExpressionItem;
      final scalar = item.expression as SqlScalarSubquery;
      expect(scalar.query.body, isA<SqlSetOperation>());
    });
  });
}
