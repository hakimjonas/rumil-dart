import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlFrom from(String source) => parseOk(source).ast!.select.from!;

SqlRelation onlyRelation(String source) => from(source).relations.single;

void main() {
  group('join types', () {
    test('bare and INNER join as inner', () {
      final bare = onlyRelation('SELECT * FROM t1 JOIN t2 ON t1.a = t2.a');
      final inner = onlyRelation(
        'SELECT * FROM t1 INNER JOIN t2 ON t1.a = t2.a',
      );
      expect((bare as SqlJoin).kind, SqlJoinKind.inner);
      expect((inner as SqlJoin).kind, SqlJoinKind.inner);
    });

    test('cross join', () {
      final join = onlyRelation('SELECT * FROM t1 CROSS JOIN t2') as SqlJoin;
      expect(join.kind, SqlJoinKind.cross);
      expect(join.criteria, isNull);
    });

    test('left, right, and full outer joins', () {
      expect(
        (onlyRelation('SELECT * FROM t1 LEFT OUTER JOIN t2') as SqlJoin).kind,
        SqlJoinKind.left,
      );
      expect(
        (onlyRelation('SELECT * FROM t1 RIGHT OUTER JOIN t2') as SqlJoin).kind,
        SqlJoinKind.right,
      );
      expect(
        (onlyRelation('SELECT * FROM t1 FULL OUTER JOIN t2') as SqlJoin).kind,
        SqlJoinKind.full,
      );
    });

    test('left semi and left anti joins', () {
      expect(
        (onlyRelation('SELECT * FROM t1 LEFT SEMI JOIN t2') as SqlJoin).kind,
        SqlJoinKind.semi,
      );
      expect(
        (onlyRelation('SELECT * FROM t1 LEFT ANTI JOIN t2') as SqlJoin).kind,
        SqlJoinKind.anti,
      );
    });

    test('natural join flag', () {
      final join = onlyRelation('SELECT * FROM t1 NATURAL JOIN t2') as SqlJoin;
      expect(join.natural, isTrue);
      expect(join.kind, SqlJoinKind.inner);
    });
  });

  group('join criteria', () {
    test('ON expression', () {
      final join =
          onlyRelation('SELECT * FROM t1 JOIN t2 ON t1.a = t2.a') as SqlJoin;
      expect(join.criteria!.on, isA<SqlBinary>());
      expect(join.criteria!.using, isEmpty);
      expect(join.nearest, isNull);
    });

    test('USING column list', () {
      final join =
          onlyRelation('SELECT * FROM t1 JOIN t2 USING (a, b)') as SqlJoin;
      expect(join.criteria!.on, isNull);
      expect(join.criteria!.using, ['a', 'b']);
      expect(join.nearest, isNull);
    });
  });

  group('nearest by', () {
    test('APPROX SIMILARITY with an explicit k', () {
      final join =
          onlyRelation(
                'SELECT * FROM users u JOIN products p '
                'APPROX NEAREST 1 BY SIMILARITY -abs(u.score - p.pscore)',
              )
              as SqlJoin;
      final nearest = join.nearest!;
      expect(nearest.approximate, isTrue);
      expect(nearest.k, 1);
      expect(nearest.distance, isFalse);
      expect(nearest.ranking, isA<SqlUnary>());
      expect(join.criteria, isNull);
    });

    test('EXACT DISTANCE with the default k', () {
      final nearest =
          (onlyRelation(
                    'SELECT * FROM users u INNER JOIN products p '
                    'EXACT NEAREST BY DISTANCE abs(u.score - p.pscore)',
                  )
                  as SqlJoin)
              .nearest!;
      expect(nearest.approximate, isFalse);
      expect(nearest.k, 1);
      expect(nearest.distance, isTrue);
    });

    test('APPROX DISTANCE with k = 2', () {
      final nearest =
          (onlyRelation(
                    'SELECT * FROM users u LEFT OUTER JOIN products p '
                    'APPROX NEAREST 2 BY DISTANCE abs(u.score - p.pscore)',
                  )
                  as SqlJoin)
              .nearest!;
      expect(nearest.approximate, isTrue);
      expect(nearest.k, 2);
      expect(nearest.distance, isTrue);
    });

    test('a subquery right side and a nondeterministic ranking', () {
      final join =
          onlyRelation(
                'SELECT * FROM users u JOIN '
                '(SELECT * FROM products WHERE false) p '
                'EXACT NEAREST 1 BY SIMILARITY rand() + p.pscore',
              )
              as SqlJoin;
      expect(join.right, isA<SqlSubquery>());
      expect(join.nearest!.ranking, isA<SqlBinary>());
    });

    test('valid nearest forms round-trip', () {
      for (final source in [
        'SELECT * FROM users u JOIN products p '
            'APPROX NEAREST 1 BY SIMILARITY -abs(u.score - p.pscore)',
        'SELECT * FROM users u INNER JOIN products p '
            'EXACT NEAREST BY DISTANCE abs(u.score - p.pscore)',
        'SELECT * FROM users u LEFT OUTER JOIN products p '
            'APPROX NEAREST 2 BY DISTANCE abs(u.score - p.pscore)',
        'SELECT * FROM users u JOIN products p '
            'APPROX NEAREST 1 BY SIMILARITY map(u.score, p.pscore)',
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });

    test('the labelled rejects stay rejected', () {
      expectRejected(
        'SELECT * FROM users u RIGHT OUTER JOIN products p '
        'APPROX NEAREST 1 BY SIMILARITY -abs(u.score - p.pscore)',
      );
      expectRejected(
        'SELECT * FROM users u JOIN products p '
        'APPROX NEAREST 0 BY SIMILARITY -abs(u.score - p.pscore)',
      );
      expectRejected(
        'SELECT * FROM users u JOIN products p '
        'APPROX NEAREST 100001 BY SIMILARITY -abs(u.score - p.pscore)',
      );
    });

    test('unsupported join types with nearest reject', () {
      const tail = 'APPROX NEAREST 1 BY SIMILARITY 1';
      for (final type in [
        'FULL OUTER JOIN',
        'CROSS JOIN',
        'LEFT SEMI JOIN',
        'LEFT ANTI JOIN',
        'SEMI JOIN',
        'ANTI JOIN',
      ]) {
        expectRejected('SELECT * FROM t1 $type t2 $tail');
      }
      expectRejected('SELECT * FROM t1 JOIN LATERAL (SELECT 1) t2 $tail');
    });

    test('a nearest clause with ON does not parse', () {
      expectRejected(
        'SELECT * FROM t1 JOIN t2 ON true APPROX NEAREST 1 BY DISTANCE 1',
      );
    });

    test('NATURAL JOIN with nearest carries the flag', () {
      final join =
          onlyRelation(
                'SELECT * FROM users u NATURAL JOIN products p '
                'APPROX NEAREST 1 BY SIMILARITY 1',
              )
              as SqlJoin;
      expect(join.natural, isTrue);
      expect(join.nearest, isNotNull);
    });

    test('a nearest join without an explicit alias', () {
      final join =
          onlyRelation(
                'SELECT * FROM users u JOIN products '
                'APPROX NEAREST 1 BY SIMILARITY 1',
              )
              as SqlJoin;
      expect((join.right as SqlTable).alias, isNull);
      expect(join.nearest, isNotNull);
    });

    test('a plain alias named APPROX or EXACT still parses', () {
      for (final alias in ['approx', 'exact']) {
        final table = onlyRelation('SELECT * FROM t $alias') as SqlTable;
        expect(table.alias!.name, alias);
      }
    });
  });

  group('relation order', () {
    test('a comma list keeps each relation separate', () {
      final relations = from('SELECT * FROM t1, t2').relations;
      expect(relations, hasLength(2));
      expect(relations[0], isA<SqlTable>());
      expect(relations[1], isA<SqlTable>());
    });

    test('a comma list can contain a join', () {
      final relations =
          from('SELECT * FROM a, b JOIN c ON b.x = c.x').relations;
      expect(relations, hasLength(2));
      expect(relations[0], isA<SqlTable>());
      expect(relations[1], isA<SqlJoin>());
      final join = relations[1] as SqlJoin;
      expect((join.left as SqlTable).name.joined, 'b');
      expect((join.right as SqlTable).name.joined, 'c');
    });

    test('consecutive joins are left-associative', () {
      final outer =
          onlyRelation(
                'SELECT * FROM a JOIN b ON a.x = b.x '
                'JOIN c ON b.y = c.y',
              )
              as SqlJoin;
      expect((outer.left as SqlJoin).left, isA<SqlTable>());
      expect((outer.left as SqlJoin).right, isA<SqlTable>());
      expect((outer.right as SqlTable).name.joined, 'c');
    });
  });

  group('aliases', () {
    test('table alias with columns', () {
      final table =
          onlyRelation('SELECT * FROM testData AS t(col1, col2)') as SqlTable;
      expect(table.alias!.name, 't');
      expect(table.alias!.columns, ['col1', 'col2']);
    });

    test('implicit table alias', () {
      final table = onlyRelation('SELECT * FROM t customer') as SqlTable;
      expect(table.alias!.name, 'customer');
    });

    test('subquery alias with columns', () {
      final subquery =
          onlyRelation('SELECT * FROM (SELECT 1) t(c1, c2)') as SqlSubquery;
      expect(subquery.alias!.name, 't');
      expect(subquery.alias!.columns, ['c1', 'c2']);
    });

    test('a strict table alias rejects join', () {
      expect(parseSql('SELECT * FROM t AS join').isSuccess, isFalse);
      expect(parseSql('SELECT * FROM t AS left').isSuccess, isFalse);
    });

    test('an AS alias accepts nonReserved words', () {
      final table = onlyRelation('SELECT * FROM t AS partition') as SqlTable;
      expect(table.alias!.name, 'partition');
    });

    test('a quoted strict word is allowed', () {
      final table = onlyRelation('SELECT * FROM t AS `join`') as SqlTable;
      expect(table.alias!.name, 'join');
    });
  });

  group('parenthesized relations', () {
    test('a join wrapped with an alias', () {
      final wrapper =
          onlyRelation('SELECT * FROM (a JOIN b ON a.x = b.x) AS x')
              as SqlAliasedRelation;
      expect(wrapper.alias.name, 'x');
      expect(wrapper.relation, isA<SqlJoin>());
    });

    test('nested parenthesized joins', () {
      final join =
          onlyRelation(
                'select * from ((A join B on (a = b)) cross join C) '
                'join D on (a = d)',
              )
              as SqlJoin;
      expect(join.kind, SqlJoinKind.inner);
      expect(join.left, isA<SqlJoin>());
    });
  });

  group('inline tables', () {
    test('multiple rows and columns with an alias', () {
      final inline =
          onlyRelation("SELECT * FROM VALUES (1, 'a'), (2, 'b') AS t(id, name)")
              as SqlInlineTable;
      expect(inline.rows, hasLength(2));
      expect(inline.rows[0], hasLength(2));
      expect(inline.rows[1], hasLength(2));
      expect(inline.alias!.name, 't');
      expect(inline.alias!.columns, ['id', 'name']);
    });

    test('multiple rows without parentheses', () {
      final inline =
          onlyRelation('SELECT * FROM VALUES 1, 2, 3') as SqlInlineTable;
      expect(inline.rows, hasLength(3));
      expect(inline.rows[0], hasLength(1));
      expect(inline.alias, isNull);
    });

    test('a valid string-to-integer cast parses', () {
      final inline =
          onlyRelation("SELECT * FROM VALUES(3, (cast('3' as int)))")
              as SqlInlineTable;
      expect(inline.rows.single, hasLength(2));
      expect(inline.rows.single.last, isA<SqlCast>());
    });

    test(
      'an eager invalid cast rejects instead of becoming a table function',
      () {
        expectRejected("SELECT * FROM VALUES(3, (cast('nan' as int)))");
        expectRejected(
          "SELECT * FROM (VALUES(3, (cast('nan' as int)))) t(a, b)",
        );
        expectRejected(
          'SELECT a, b, SUM(b) OVER(ORDER BY A ROWS BETWEEN 1 PRECEDING '
          'AND CURRENT ROW) FROM (VALUES(1,1),(2,2),(3,(cast(\'nan\' as int))),'
          '(4,3),(5,4)) t(a,b)',
        );
      },
    );
  });

  group('table functions', () {
    test('range without an alias', () {
      final function =
          onlyRelation('SELECT * FROM range(10)') as SqlTableFunction;
      expect(function.name.joined, 'range');
      expect(function.arguments, hasLength(1));
      expect(function.alias, isNull);
    });

    test('range with an alias column list', () {
      final function =
          onlyRelation('SELECT * FROM range(0, 2) t(i)') as SqlTableFunction;
      expect(function.arguments, hasLength(2));
      expect(function.alias!.name, 't');
      expect(function.alias!.columns, ['i']);
    });

    test('named, positional, and lambda arguments mix', () {
      final function =
          onlyRelation('SELECT * FROM range(1, n => 2, x -> x + 1)')
              as SqlTableFunction;
      expect(function.arguments, hasLength(3));
      expect(function.arguments[0], isA<SqlNumber>());
      expect(function.arguments[1], isA<SqlNamedArgument>());
      expect(function.arguments[2], isA<SqlLambda>());
    });

    test('a named table-function argument', () {
      final function =
          onlyRelation(
                "SELECT * FROM variant_explode(input => parse_json('[]'))",
              )
              as SqlTableFunction;
      final named = function.arguments.single as SqlNamedArgument;
      expect(named.name, 'input');
      expect(named.value, isA<SqlFunctionCall>());
    });

    test('duplicate named-argument keys parse', () {
      final function =
          onlyRelation(
                'SELECT * FROM UDTFForwardStateFromAnalyzeWithKwargs('
                'argument => 1, argument => 2)',
              )
              as SqlTableFunction;
      expect(
        [
          for (final argument in function.arguments)
            (argument as SqlNamedArgument).name,
        ],
        ['argument', 'argument'],
      );
    });
  });

  group('table arguments', () {
    test('partition and order', () {
      final function =
          onlyRelation('SELECT * FROM F(TABLE(t2) PARTITION BY c ORDER BY x)')
              as SqlTableFunction;
      final table = function.arguments.single as SqlTableArgument;
      expect(table.name!.joined, 't2');
      expect(table.alias, isNull);
      expect((table.partitionBy.single as SqlColumn).name.joined, 'c');
      expect(table.orderBy.single.expression, isA<SqlColumn>());
      expect(table.singlePartition, isFalse);
    });

    test('single partition', () {
      final table =
          (onlyRelation('SELECT * FROM F(TABLE(t2) WITH SINGLE PARTITION)')
                      as SqlTableFunction)
                  .arguments
                  .single
              as SqlTableArgument;
      expect(table.singlePartition, isTrue);
      expect(table.partitionBy, isEmpty);
    });

    test('partition alone and an empty table argument', () {
      final partition =
          (onlyRelation('SELECT * FROM F(TABLE(t2) PARTITION BY c)')
                      as SqlTableFunction)
                  .arguments
                  .single
              as SqlTableArgument;
      expect(partition.partitionBy, hasLength(1));
      expect(partition.orderBy, isEmpty);
      final empty =
          (onlyRelation('SELECT * FROM F(TABLE(t2))') as SqlTableFunction)
                  .arguments
                  .single
              as SqlTableArgument;
      expect(empty.partitionBy, isEmpty);
      expect(empty.orderBy, isEmpty);
      expect(empty.singlePartition, isFalse);
    });

    test('an alias and the DISTRIBUTE/SORT spellings', () {
      final table =
          (onlyRelation('SELECT * FROM F(TABLE(t2) t DISTRIBUTE BY c SORT BY x DESC)')
                      as SqlTableFunction)
                  .arguments
                  .single
              as SqlTableArgument;
      expect(table.alias, 't');
      expect(table.partitionBy, hasLength(1));
      expect(table.orderBy.single.direction, SqlSortDirection.descending);
    });

    test('a query table argument', () {
      final table =
          (onlyRelation('SELECT * FROM F(TABLE(SELECT 1) WITH SINGLE PARTITION)')
                      as SqlTableFunction)
                  .arguments
                  .single
              as SqlTableArgument;
      expect(table.query, isA<SqlQuery>());
      expect(table.name, isNull);
      expect(table.singlePartition, isTrue);
    });

    test('the table query primary is unchanged', () {
      expect(parseOk('TABLE t2').ast!.body, isA<SqlTableQuery>());
    });

    test('the partitioning clause is not a relation clause', () {
      expectRejected('SELECT * FROM t2 PARTITION BY c');
    });

    test('the table-argument forms round-trip', () {
      for (final source in [
        'SELECT * FROM F(TABLE(t2) PARTITION BY c ORDER BY x)',
        'SELECT * FROM F(TABLE(t2) WITH SINGLE PARTITION)',
        'SELECT * FROM F(TABLE t2 AS x PARTITION BY c)',
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });
  });

  group('lateral', () {
    test('a lateral subquery in a comma list', () {
      final relations =
          from('SELECT * FROM t1, LATERAL (SELECT t1.c1 FROM t2)').relations;
      expect(relations[0], isA<SqlTable>());
      final lateral = relations[1] as SqlLateralRelation;
      expect(lateral.relation, isA<SqlSubquery>());
    });

    test('a join with LATERAL', () {
      final join =
          onlyRelation('SELECT * FROM t1 JOIN LATERAL (SELECT 1) x ON true')
              as SqlJoin;
      expect(join.lateral, isTrue);
      expect(join.right, isA<SqlSubquery>());
    });
  });
}
