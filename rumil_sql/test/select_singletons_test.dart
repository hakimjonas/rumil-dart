import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlPipe pipeOf(String source) {
  final parsed = parseOk(source);
  return parsed.ast!.body as SqlPipe;
}

void main() {
  group('identifier-lite table function name', () {
    test('an expression name takes the second argument list', () {
      final select = selectOf(
        parseOk("SELECT * FROM IDENTIFIER('ra' || 'nge')(0, 1)"),
      );
      final function = select.from!.relations.single as SqlTableFunction;
      expect(function.name.parts, ["'ra' || 'nge'"]);
      expect(function.arguments, hasLength(2));
      expect(
        function.arguments.map((argument) => (argument as SqlNumber).raw),
        ['0', '1'],
      );
    });

    test('a string name resolves to the function name', () {
      final select = selectOf(
        parseOk("SELECT * FROM IDENTIFIER('range')(0, 1)"),
      );
      final function = select.from!.relations.single as SqlTableFunction;
      expect(function.name.joined, 'range');
      expect(function.arguments, hasLength(2));
    });

    test('a single argument list stays the IDENTIFIER call', () {
      final select = selectOf(parseOk("SELECT * FROM IDENTIFIER('s.tab')"));
      final function = select.from!.relations.single as SqlTableFunction;
      expect(function.name.joined, 'IDENTIFIER');
      expect(function.arguments, hasLength(1));
    });
  });

  group('identifier-lite alias', () {
    test('AS IDENTIFIER names the item', () {
      final select = selectOf(parseOk("SELECT 1 AS IDENTIFIER('col1')"));
      final item = select.items.single as SqlExpressionItem;
      expect(item.alias, 'col1');
    });

    test('a dotted alias literal still rejects', () {
      expectRejected("SELECT 1 AS IDENTIFIER('a.b')");
    });

    test('a plain alias is unchanged', () {
      final select = selectOf(parseOk('SELECT 1 AS x'));
      expect((select.items.single as SqlExpressionItem).alias, 'x');
    });
  });

  group('pipe aggregate group by', () {
    test('the empty list parses group with the by alias', () {
      final pipe = pipeOf('table other\n|> aggregate group by');
      final aggregate = pipe.operator as SqlPipeAggregate;
      expect(aggregate.groupBy, isEmpty);
      final item = aggregate.items.single as SqlExpressionItem;
      expect((item.expression as SqlColumn).name.joined, 'group');
      expect(item.alias, 'by');
    });

    test('a non-empty list stays a GROUP BY clause', () {
      final pipe = pipeOf('table other\n|> aggregate group by a');
      final aggregate = pipe.operator as SqlPipeAggregate;
      expect(aggregate.items, isEmpty);
      expect(aggregate.groupBy, hasLength(1));
    });
  });

  group('pipe select window clauses', () {
    test('two clauses keep both windows in source order', () {
      final pipe = pipeOf(
        'table t\n'
        '|> select a, sum(b) over w1\n'
        '   window w1 as (partition by a)\n'
        '   window w2 as (order by b)',
      );
      final select = pipe.operator as SqlPipeSelect;
      expect(select.windows.map((window) => window.name), ['w1', 'w2']);
    });

    test('one clause keeps its existing shape', () {
      final pipe = pipeOf('table t\n|> select a window w as (partition by a)');
      final select = pipe.operator as SqlPipeSelect;
      expect(select.windows.map((window) => window.name), ['w']);
    });
  });

  group('parenthesized star', () {
    test('(*) is the star expression', () {
      final select = selectOf(parseOk('SELECT (*) FROM v1'));
      final item = select.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlStar>());
    });

    test('SELECT * keeps its star item', () {
      final select = selectOf(parseOk('SELECT * FROM v1'));
      expect(select.items.single, isA<SqlStarItem>());
    });
  });

  group('the blocked hivevar template', () {
    test('the raw hivevar template is not a parser form', () {
      expectRejected(
        r"SELECT IDENTIFIER(${colname} || '_1') FROM VALUES(1) AS T(c_1)",
      );
    });
  });

  group('round-trip', () {
    test('each fixed statement round-trips', () {
      for (final source in [
        "SELECT * FROM IDENTIFIER('ra' || 'nge')(0, 1)",
        "SELECT 1 AS IDENTIFIER('col1')",
        'table other\n|> aggregate group by',
        'table t\n|> select a window w1 as (partition by a) '
            'window w2 as (order by a)',
        'SELECT (*) FROM v1',
      ]) {
        parseOk(source);
      }
    });
  });
}
