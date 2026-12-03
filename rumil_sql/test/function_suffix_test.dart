import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlFunctionCall callOf(String source) =>
    onlyExpression(source) as SqlFunctionCall;

void main() {
  group('FILTER', () {
    test('a comparison condition', () {
      final call = callOf('SELECT count(x) FILTER (WHERE y > 0)');
      expect(call.name.joined, 'count');
      expect(call.filter, isA<SqlBinary>());
    });

    test('star and DISTINCT arguments', () {
      final star = callOf('SELECT count(*) FILTER (WHERE y)');
      expect(star.star, isTrue);
      expect(star.filter, isA<SqlColumn>());
      final distinct = callOf('SELECT count(DISTINCT x) FILTER (WHERE y)');
      expect(distinct.distinct, isTrue);
      expect(distinct.arguments, hasLength(1));
    });

    test('multiple filtered aggregates', () {
      final select =
          parseOk(
            'SELECT count(a) FILTER (WHERE a > 0), '
            'sum(b) FILTER (WHERE b < 0) FROM t',
          ).ast!.select;
      expect(select.items, hasLength(2));
      expect(
        (select.items[0] as SqlExpressionItem).expression,
        isA<SqlFunctionCall>(),
      );
    });

    test('in HAVING and ORDER BY', () {
      final query =
          parseOk(
            'SELECT a FROM t GROUP BY a '
            'HAVING count(*) FILTER (WHERE b) > 0 '
            'ORDER BY count(*) FILTER (WHERE b)',
          ).ast!;
      expect(query.select.having, isA<SqlBinary>());
      expect(query.orderBy.single.expression, isA<SqlFunctionCall>());
    });
  });

  group('WITHIN GROUP', () {
    test('one sort key', () {
      final call = callOf('SELECT listagg(x) WITHIN GROUP (ORDER BY y)');
      expect(call.withinGroup, hasLength(1));
      expect(call.withinGroup!.single.nulls, isNull);
    });

    test('direction and NULLS ordering', () {
      final call = callOf(
        "SELECT listagg(DISTINCT x, ',') "
        'WITHIN GROUP (ORDER BY y DESC NULLS FIRST)',
      );
      expect(call.distinct, isTrue);
      expect(call.arguments, hasLength(2));
      final key = call.withinGroup!.single;
      expect(key.direction, SqlSortDirection.descending);
      expect(key.nulls, SqlNullsOrdering.first);
    });

    test('multiple sort keys', () {
      final call = callOf(
        'SELECT listagg(x) WITHIN GROUP '
        '(ORDER BY a ASC, b DESC NULLS LAST)',
      );
      expect(call.withinGroup, hasLength(2));
      expect(call.withinGroup![0].direction, SqlSortDirection.ascending);
      expect(call.withinGroup![1].nulls, SqlNullsOrdering.last);
    });
  });

  group('composition', () {
    test('WITHIN GROUP then FILTER', () {
      final call = callOf(
        'SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY x) '
        'FILTER (WHERE y > 0)',
      );
      expect(call.withinGroup, isNotNull);
      expect(call.filter, isA<SqlBinary>());
    });

    test('FILTER then OVER', () {
      final call = callOf(
        'SELECT sum(x) FILTER (WHERE y) OVER (PARTITION BY z)',
      );
      expect(call.filter, isA<SqlColumn>());
      expect(call.window, isNotNull);
    });

    test('WITHIN GROUP then OVER', () {
      final call = callOf(
        'SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY x) '
        'OVER (PARTITION BY z)',
      );
      expect(call.withinGroup, isNotNull);
      expect(call.window, isNotNull);
    });

    test('pipe SELECT, pipe AGGREGATE, and subquery', () {
      final pipeSelect =
          parseOk('TABLE t |> SELECT count(x) FILTER (WHERE y)').ast!.body
              as SqlPipe;
      expect(pipeSelect.operator, isA<SqlPipeSelect>());

      final pipeAggregate =
          parseOk(
                'TABLE t |> AGGREGATE listagg(x) WITHIN GROUP (ORDER BY y)',
              ).ast!.body
              as SqlPipe;
      expect(pipeAggregate.operator, isA<SqlPipeAggregate>());

      final subquery =
          parseOk(
            'SELECT * FROM (SELECT count(x) FILTER (WHERE y) FROM t) q',
          ).ast!;
      expect(subquery.body, isA<SqlSelect>());
    });
  });

  group('IGNORE/RESPECT NULLS', () {
    test('IGNORE NULLS before OVER', () {
      final call = callOf('SELECT lead(v) IGNORE NULLS OVER w');
      expect(call.nulls, SqlNullsOption.ignore);
      expect(call.window, isNotNull);
    });

    test('RESPECT NULLS before OVER', () {
      final call = callOf('SELECT lag(v) RESPECT NULLS OVER w');
      expect(call.nulls, SqlNullsOption.respect);
      expect(call.window, isNotNull);
    });

    test('IGNORE NULLS without OVER', () {
      final call = callOf('SELECT lead(v) IGNORE NULLS');
      expect(call.nulls, SqlNullsOption.ignore);
      expect(call.window, isNull);
    });

    test('FILTER then IGNORE NULLS then OVER', () {
      final call = callOf(
        'SELECT lead(v) FILTER (WHERE x) IGNORE NULLS OVER w',
      );
      expect(call.filter, isA<SqlColumn>());
      expect(call.nulls, SqlNullsOption.ignore);
      expect(call.window, isNotNull);
    });

    test('a call without the option keeps none', () {
      final call = callOf('SELECT lead(v) OVER w');
      expect(call.nulls, SqlNullsOption.none);
      expect(call.toString(), contains('OVER SqlWindowReference(w)'));
      expect(call.toString(), isNot(contains('NULLS')));
    });
  });

  group('sort-item NULLS ordering', () {
    test('query-level ORDER BY', () {
      final query = parseOk('SELECT a FROM t ORDER BY a NULLS LAST').ast!;
      expect(query.orderBy.single.direction, SqlSortDirection.unspecified);
      expect(query.orderBy.single.nulls, SqlNullsOrdering.last);
    });

    test('direction plus NULLS', () {
      final query = parseOk('SELECT a FROM t ORDER BY a ASC NULLS LAST').ast!;
      expect(query.orderBy.single.direction, SqlSortDirection.ascending);
      expect(query.orderBy.single.nulls, SqlNullsOrdering.last);
    });

    test('window ORDER BY', () {
      final call = callOf('SELECT sum(x) OVER (ORDER BY a DESC NULLS FIRST)');
      final window = call.window! as SqlWindowDefinition;
      final key = window.orderBy.single;
      expect(key.direction, SqlSortDirection.descending);
      expect(key.nulls, SqlNullsOrdering.first);
    });
  });

  group('rejections', () {
    test('empty or incomplete WITHIN GROUP', () {
      expectRejected('SELECT f(x) WITHIN GROUP ()');
      expectRejected('SELECT f(x) WITHIN GROUP (ORDER BY)');
      expectRejected('SELECT f(x) WITHIN GROUP');
    });

    test('empty or incomplete FILTER', () {
      expectRejected('SELECT f(x) FILTER ()');
      expectRejected('SELECT f(x) FILTER (WHERE)');
      expectRejected('SELECT f(x) FILTER (SELECT 1)');
      expectRejected('SELECT g(f(x) FILTER)');
      expectRejected('SELECT g(f(x) WITHIN)');
    });

    test('suffix order and repetition', () {
      expectRejected('SELECT f(x) FILTER (WHERE y) WITHIN GROUP (ORDER BY z)');
      expectRejected('SELECT f(x) FILTER (WHERE y) FILTER (WHERE z)');
      expectRejected(
        'SELECT f(x) WITHIN GROUP (ORDER BY y) '
        'WITHIN GROUP (ORDER BY z)',
      );
      expectRejected('SELECT f(x) OVER w IGNORE NULLS');
      expectRejected('SELECT f IGNORE NULLS(x)');
      expectRejected('SELECT f(x) NULLS OVER w');
    });
  });

  group('named arguments', () {
    test('a named argument is a distinct node in the call arguments', () {
      final call = callOf("SELECT mask('AbCD', lowerChar => 'q')");
      expect(call.arguments, hasLength(2));
      expect(call.arguments[0], isA<SqlString>());
      final named = call.arguments[1] as SqlNamedArgument;
      expect(named.name, 'lowerChar');
      expect(named.value, isA<SqlString>());
    });

    test('positional, named, and lambda arguments mix', () {
      final call = callOf('SELECT f(1, x => y, z -> z + 1)');
      expect(call.arguments, hasLength(3));
      expect(call.arguments[0], isA<SqlNumber>());
      expect(call.arguments[1], isA<SqlNamedArgument>());
      expect(call.arguments[2], isA<SqlLambda>());
    });

    test('duplicate keys parse', () {
      final call = callOf('SELECT f(x => 1, x => 2)');
      expect(call.arguments, hasLength(2));
      expect(
        [
          for (final argument in call.arguments)
            (argument as SqlNamedArgument).name,
        ],
        ['x', 'x'],
      );
    });

    test('a lambda may be a named-argument value', () {
      final call = callOf('SELECT f(x => y -> y + 1)');
      final named = call.arguments.single as SqlNamedArgument;
      expect(named.name, 'x');
      expect(named.value, isA<SqlLambda>());
    });

    test('identifier-lite keys', () {
      final call = callOf('SELECT f(`a.b` => 1, x => 2)');
      expect(
        [
          for (final argument in call.arguments)
            (argument as SqlNamedArgument).name,
        ],
        ['a.b', 'x'],
      );
      expect(
        (callOf("SELECT f(IDENTIFIER('k') => 1)").arguments.single
                as SqlNamedArgument)
            .name,
        'k',
      );
    });

    test('a qualified key rejects', () {
      expectRejected('SELECT f(a.b => 1)');
    });

    test('a named argument outside an argument list rejects', () {
      expectRejected("SELECT IDENTIFIER('x') => 1");
    });
  });

  group('names and aliases', () {
    test('FILTER and WITHIN remain usable as names', () {
      expect(callOf('SELECT filter(x)').name.joined, 'filter');
      expect(callOf('SELECT within(x)').name.joined, 'within');
      final select = parseOk('SELECT a.filter, a.within FROM t').ast!.select;
      expect(
        (select.items[0] as SqlExpressionItem).expression,
        isA<SqlColumn>(),
      );
      expect(
        (select.items[1] as SqlExpressionItem).expression,
        isA<SqlColumn>(),
      );
    });

    test('bare aliases after a call', () {
      final filter = parseOk('SELECT count(x) filter FROM t').ast!.select;
      expect((filter.items.single as SqlExpressionItem).alias, 'filter');
      final within = parseOk('SELECT count(x) within FROM t').ast!.select;
      expect((within.items.single as SqlExpressionItem).alias, 'within');
    });

    test('IDENTIFIER stays identifier-lite without suffixes', () {
      expectRejected("SELECT IDENTIFIER('a b')");
      final call = callOf("SELECT IDENTIFIER('a b') FILTER (WHERE y)");
      expect(call.filter, isNotNull);
    });
  });
}
