import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlQuery queryOf(String source) => parseOk(source).ast!;

SqlPipe pipeOf(SqlQuery query) => query.body as SqlPipe;

void expectRejected(String source) {
  final result = parseSql(source);
  expect(result, isNot(isA<Success<ParseError, SqlParsed>>()), reason: source);
  final errors = switch (result) {
    Failure(:final errorThunk) => errorThunk(),
    Partial(:final errorThunk) => errorThunk(),
    _ => const <ParseError>[],
  };
  expect(errors, isNotEmpty, reason: source);
  expect(
    errors.any((error) => error.location.offset > 0),
    isTrue,
    reason: 'the rejection must be located: $source',
  );
}

void main() {
  group('pipe right sides', () {
    test('SELECT with quantifiers and group by', () {
      final pipe = pipeOf(
        queryOf('TABLE t |> SELECT DISTINCT x, y GROUP BY x'),
      );
      final op = pipe.operator as SqlPipeSelect;
      expect(op.quantifier, SqlQuantifier.distinct);
      expect(op.items, hasLength(2));
      final grouping = op.groupBy.single as SqlGroupingExpression;
      expect(grouping.expression, isA<SqlColumn>());
      expect((pipe.input as SqlTableQuery).name.joined, 't');
    });

    test('WHERE', () {
      final op = pipeOf(queryOf('TABLE t |> WHERE x > 1')).operator;
      expect(op, isA<SqlPipeWhere>());
      expect((op as SqlPipeWhere).condition, isA<SqlBinary>());
    });

    test('EXTEND with aliases, star, and aggregates', () {
      final op = pipeOf(queryOf('TABLE t |> EXTEND x + 1 AS z, *')).operator;
      final extend = op as SqlPipeExtend;
      expect(extend.items, hasLength(2));
      expect((extend.items.first as SqlExpressionItem).alias, 'z');
      expect(extend.items.last, isA<SqlStarItem>());
      expect(
        pipeOf(queryOf('TABLE t |> EXTEND sum(x) AS z')).operator,
        isA<SqlPipeExtend>(),
      );
    });

    test('SET with one and several assignments', () {
      final one =
          pipeOf(queryOf('TABLE t |> SET x = 1')).operator as SqlPipeSet;
      expect(one.assignments.single.name.joined, 'x');
      expect(one.assignments.single.expression, isA<SqlNumber>());
      final many =
          pipeOf(queryOf('TABLE t |> SET x = 1, y = x + 1')).operator
              as SqlPipeSet;
      expect(many.assignments, hasLength(2));
    });

    test('DROP one and several names', () {
      final op =
          pipeOf(queryOf('TABLE t |> DROP x, y')).operator as SqlPipeDrop;
      expect(op.names.map((name) => name.joined), ['x', 'y']);
    });

    test('AS with an identifier and with IDENTIFIER literal', () {
      expect(
        (pipeOf(queryOf('TABLE t |> AS u')).operator as SqlPipeAlias).alias,
        'u',
      );
      expect(
        (pipeOf(queryOf("TABLE t |> AS IDENTIFIER('pipe_alias')")).operator
                as SqlPipeAlias)
            .alias,
        'pipe_alias',
      );
    });

    test('AGGREGATE with items and group by aliases', () {
      final op =
          pipeOf(
                queryOf(
                  'TABLE t |> AGGREGATE sum(x) AS s GROUP BY a + 1 AS gkey',
                ),
              ).operator
              as SqlPipeAggregate;
      expect(op.items, hasLength(1));
      final grouping = op.groupBy.single as SqlGroupingExpression;
      expect(grouping.alias, 'gkey');
      expect(grouping.expression, isA<SqlBinary>());
    });

    test('AGGREGATE accepts a non-aggregate expression', () {
      expect(
        pipeOf(queryOf('TABLE t |> AGGREGATE a')).operator,
        isA<SqlPipeAggregate>(),
      );
    });

    test('JOIN with each kind and criteria', () {
      for (final join in [
        'JOIN u ON t.x = u.x',
        'INNER JOIN u USING (x)',
        'CROSS JOIN u',
        'LEFT JOIN u ON t.x = u.x',
        'RIGHT JOIN u ON t.x = u.x',
        'FULL JOIN u ON t.x = u.x',
        'SEMI JOIN u ON t.x = u.x',
        'ANTI JOIN u ON t.x = u.x',
        'NATURAL JOIN u',
        'JOIN LATERAL (SELECT 1) ON true',
      ]) {
        final op = pipeOf(queryOf('TABLE t |> $join')).operator;
        expect(op, isA<SqlPipeJoin>(), reason: join);
      }
    });

    test('ORDER BY and LIMIT are separate pipe operators', () {
      expect(
        pipeOf(queryOf('TABLE t |> ORDER BY x')).operator,
        isA<SqlPipeOrderBy>(),
      );
      expect(
        pipeOf(queryOf('TABLE t |> LIMIT 1')).operator,
        isA<SqlPipeLimit>(),
      );
    });

    test('LIMIT with OFFSET carries the offset', () {
      final limit =
          pipeOf(queryOf('TABLE t |> LIMIT 2 OFFSET 1')).operator
              as SqlPipeLimit;
      expect((limit.limit as SqlLimitExpression).expression, isA<SqlNumber>());
      expect((limit.offset!.expression as SqlNumber).raw, '1');
    });

    test('LIMIT ALL with OFFSET carries the offset', () {
      final limit =
          pipeOf(queryOf('TABLE t |> LIMIT ALL OFFSET 0')).operator
              as SqlPipeLimit;
      expect(limit.limit, isA<SqlLimitAll>());
      expect((limit.offset!.expression as SqlNumber).raw, '0');
    });

    test('OFFSET alone is a pipe operator', () {
      final offset =
          pipeOf(queryOf('TABLE t |> OFFSET 1')).operator as SqlPipeOffset;
      expect((offset.offset.expression as SqlNumber).raw, '1');
    });

    test('a pipe offset stays in a chain', () {
      final outer = queryOf('TABLE t |> OFFSET 1 |> WHERE x').body as SqlPipe;
      expect(outer.operator, isA<SqlPipeWhere>());
      final inner = outer.input as SqlPipe;
      expect(inner.operator, isA<SqlPipeOffset>());
      expect(
        ((inner.operator as SqlPipeOffset).offset.expression as SqlNumber).raw,
        '1',
      );
    });

    test('a set-operation right side lowers to SqlSetOperation', () {
      final query = queryOf('TABLE t |> UNION ALL SELECT 1');
      final op = query.body as SqlSetOperation;
      expect(op.kind, SqlSetOperationKind.union);
      expect(op.all, isTrue);
      expect(op.left, isA<SqlTableQuery>());
      expect(op.right, isA<SqlSelect>());
    });
  });

  group('spellings and precedence', () {
    test('both pipe spellings parse', () {
      expect(
        pipeOf(queryOf('TABLE t |> SELECT x')).operator,
        isA<SqlPipeSelect>(),
      );
      expect(
        pipeOf(queryOf('TABLE t | SELECT x')).operator,
        isA<SqlPipeSelect>(),
      );
    });

    test('mixed spellings chain', () {
      final outer = pipeOf(queryOf('TABLE t |> SELECT x | WHERE y'));
      expect(outer.operator, isA<SqlPipeWhere>());
    });

    test('A UNION B |> SELECT x is a pipe of the union', () {
      final body = queryOf('SELECT 1 UNION SELECT 2 |> SELECT x').body;
      final pipe = body as SqlPipe;
      expect(pipe.input, isA<SqlSetOperation>());
      expect((pipe.input as SqlSetOperation).kind, SqlSetOperationKind.union);
      expect(pipe.operator, isA<SqlPipeSelect>());
    });

    test('A |> SELECT x UNION B is a union of the pipe', () {
      final body =
          queryOf('SELECT 1 |> SELECT x UNION SELECT 2').body
              as SqlSetOperation;
      expect(body.kind, SqlSetOperationKind.union);
      expect(body.left, isA<SqlPipe>());
      expect(body.right, isA<SqlSelect>());
    });

    test('A INTERSECT B |> SELECT x is a pipe of the intersect', () {
      final pipe =
          queryOf('SELECT 1 INTERSECT SELECT 2 |> SELECT x').body as SqlPipe;
      expect(
        (pipe.input as SqlSetOperation).kind,
        SqlSetOperationKind.intersect,
      );
    });

    test('a pipe chain is left-associative', () {
      final outer = queryOf('TABLE t |> SELECT x |> WHERE y').body as SqlPipe;
      expect(outer.operator, isA<SqlPipeWhere>());
      expect(outer.input, isA<SqlPipe>());
    });

    test('ORDER BY after a pipe chain is query-level', () {
      final query = queryOf('TABLE t |> SELECT x ORDER BY y');
      expect(query.body, isA<SqlPipe>());
      expect(query.orderBy, hasLength(1));
    });

    test('|> ORDER BY is a pipe operator', () {
      final query = queryOf('TABLE t |> ORDER BY x');
      final pipe = query.body as SqlPipe;
      expect(pipe.operator, isA<SqlPipeOrderBy>());
      expect(query.orderBy, isEmpty);
    });

    test('|> LIMIT then outer ORDER BY', () {
      final query = queryOf('TABLE t |> LIMIT 1 ORDER BY x');
      expect(query.body, isA<SqlPipe>());
      expect(query.orderBy, hasLength(1));
    });

    test('bitwise OR is not a pipe', () {
      final select = queryOf('SELECT 3 | 4 AS result').body as SqlSelect;
      final item = select.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlBinary>());
      expect((item.expression as SqlBinary).operator, '|');
    });
  });

  group('pipes in subqueries', () {
    test('FROM, EXISTS, IN, and scalar', () {
      final fromQuery = queryOf('SELECT * FROM (TABLE t |> SELECT x) q');
      final fromSelect = fromQuery.body as SqlSelect;
      final subquery = fromSelect.from!.relations.single as SqlSubquery;
      expect(subquery.query.body, isA<SqlPipe>());

      final existsQuery = queryOf(
        'SELECT 1 WHERE EXISTS (TABLE t |> SELECT x)',
      );
      final exists = (existsQuery.body as SqlSelect).where as SqlExists;
      expect(exists.query.body, isA<SqlPipe>());

      final inQuery = queryOf('SELECT 1 WHERE 1 IN (TABLE t |> SELECT x)');
      final inSubquery = (inQuery.body as SqlSelect).where as SqlInSubquery;
      expect(inSubquery.query.body, isA<SqlPipe>());

      final scalarQuery = queryOf('SELECT (TABLE t |> SELECT x)');
      final scalar =
          ((scalarQuery.body as SqlSelect).items.single as SqlExpressionItem)
                  .expression
              as SqlScalarSubquery;
      expect(scalar.query.body, isA<SqlPipe>());
    });

    test('a parenthesized pipe in a set operation', () {
      final body =
          queryOf('(TABLE t |> SELECT x) UNION SELECT y').body
              as SqlSetOperation;
      expect(body.left, isA<SqlParenthesizedQuery>());
      expect((body.left as SqlParenthesizedQuery).query.body, isA<SqlPipe>());
    });
  });

  group('parser-suite pipe accepts', () {
    test('AS IDENTIFIER before SELECT', () {
      final query = queryOf(
        'SELECT * FROM VALUES(1, 2) AS T(c1, c2) '
        "|> AS IDENTIFIER('pipe_alias') |> SELECT c1, c2",
      );
      expect(query.body, isA<SqlPipe>());
    });

    test('AS IDENTIFIER before star', () {
      final query = queryOf(
        'SELECT c1, c2 FROM VALUES(1, 2) AS T(c1, c2) '
        "|> AS IDENTIFIER('my_result') |> SELECT *",
      );
      expect(query.body, isA<SqlPipe>());
    });
  });

  group('rejections', () {
    test('empty right side', () {
      expectRejected('TABLE t |>');
      expectRejected('TABLE t |');
    });

    test('SET multi-part key and alias', () {
      expectRejected('TABLE t |> SET col.i1 = 42');
      expectRejected('TABLE t |> SET x = 1 AS z');
    });

    test('AS is one identifier', () {
      for (final alias in ['u, v', '1 + 2', 'u-v', 'u@v']) {
        expectRejected('TABLE t |> AS $alias');
      }
    });

    test('AS IDENTIFIER literal must name exactly one part', () {
      expectRejected("TABLE t |> AS IDENTIFIER('')");
      expectRejected("TABLE t |> AS IDENTIFIER('a b')");
      expectRejected("TABLE t |> AS IDENTIFIER('a.b')");
    });

    test('AS IDENTIFIER decodes a single backtick-quoted part', () {
      final spaced =
          pipeOf(queryOf("TABLE t |> AS IDENTIFIER('`a b`')")).operator
              as SqlPipeAlias;
      expect(spaced.alias, 'a b');
      final dotted =
          pipeOf(queryOf("TABLE t |> AS IDENTIFIER('`a.b`')")).operator
              as SqlPipeAlias;
      expect(dotted.alias, 'a.b');
    });

    test('EXTEND DISTINCT is not a named expression', () {
      expectRejected('TABLE t |> EXTEND DISTINCT x AS z');
    });

    test('AGGREGATE requires a list or grouping', () {
      expectRejected('TABLE other |> AGGREGATE');
    });

    test('AGGREGATE rejects grouping analytics and functions', () {
      expectRejected('TABLE t |> AGGREGATE sum(x) GROUP BY ALL');
      expectRejected('TABLE t |> AGGREGATE GROUPING(a)');
      expectRejected('TABLE t |> AGGREGATE GROUPING_ID(a)');
    });

    test('AGGREGATE rejects every grouping-analytics form', () {
      for (final grouping in [
        'ROLLUP(a)',
        'CUBE(a)',
        'GROUPING SETS (a)',
        'GROUPING SETS ((a), (b))',
        'GROUPING SETS (ROLLUP(a))',
        'a WITH ROLLUP',
        'a WITH CUBE',
        'a GROUPING SETS (b)',
        'a, CUBE(b)',
      ]) {
        expectRejected('TABLE t |> AGGREGATE sum(x) GROUP BY $grouping');
      }
    });

    test('AGGREGATE rejects window functions', () {
      expectRejected('TABLE t |> AGGREGATE sum(a) OVER () GROUP BY b');
    });

    test('a pipe SELECT rejects a grouping alias', () {
      expectRejected('TABLE t |> SELECT x GROUP BY y AS z');
    });

    test('a pipe allows one result clause', () {
      expectRejected('TABLE t |> ORDER BY x LIMIT 1');
      expectRejected('TABLE t |> ORDER BY x OFFSET 1');
      expectRejected('TABLE t |> ORDER BY x LIMIT 1 OFFSET 1');
    });

    test('a pipe offset requires an expression', () {
      expectRejected('TABLE t |> OFFSET');
    });

    test('a pipe allows one join', () {
      expectRejected('TABLE t |> INNER JOIN a INNER JOIN b');
    });

    test('FROM is not a right side', () {
      expectRejected('TABLE t |> FROM t');
    });
  });
}
