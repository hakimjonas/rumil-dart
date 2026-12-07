import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExpression expressionOf(String source) => onlyExpression('SELECT $source');

SqlSelect selectOfSource(String source) => parseOk(source).ast!.select;

void main() {
  group('current-like names', () {
    test('the seven pinned names are columns', () {
      const names = [
        'CURRENT_DATE',
        'CURRENT_TIMESTAMP',
        'CURRENT_USER',
        'USER',
        'SESSION_USER',
        'CURRENT_TIME',
        'CURRENT_PATH',
      ];
      for (final name in names) {
        final node = expressionOf(name);
        expect(node, isA<SqlColumn>(), reason: name);
        expect((node as SqlColumn).name.joined, name, reason: name);
      }
    });

    test('a following parenthesis stays a function call', () {
      final node = expressionOf('CURRENT_DATE()');
      expect(node, isA<SqlFunctionCall>());
      expect((node as SqlFunctionCall).arguments, isEmpty);
    });
  });

  group('datetime unit calls', () {
    test('the seven names take a unit and two values', () {
      const sources = [
        'TIMESTAMPADD(DAY, 1, ts)',
        'DATEADD(DAY, 1, ts)',
        'DATE_ADD(DAY, 1, ts)',
        'TIMESTAMPDIFF(DAY, a, b)',
        'DATEDIFF(DAY, a, b)',
        'DATE_DIFF(DAY, a, b)',
        'TIMEDIFF(DAY, a, b)',
      ];
      for (final source in sources) {
        final node = expressionOf(source) as SqlFunctionCall;
        expect(node.arguments, hasLength(3), reason: source);
        expect(node.arguments.first, isA<SqlColumn>(), reason: source);
      }
    });

    test('every datetimeUnit keyword is accepted', () {
      const units = [
        'YEAR',
        'QUARTER',
        'MONTH',
        'WEEK',
        'DAY',
        'DAYOFYEAR',
        'HOUR',
        'MINUTE',
        'SECOND',
        'MILLISECOND',
        'MICROSECOND',
      ];
      for (final unit in units) {
        final node =
            expressionOf('TIMESTAMPADD($unit, 1, ts)') as SqlFunctionCall;
        expect(
          (node.arguments.first as SqlColumn).name.joined,
          unit,
          reason: unit,
        );
      }
    });

    test('a string unit stays rejected', () {
      expectRejected("SELECT TIMESTAMPADD('day', 1, ts)");
      expectRejected("SELECT TIMESTAMPDIFF('day', a, b)");
    });
  });

  group('first, any_value, and last', () {
    test('the plain and IGNORE NULLS forms', () {
      for (final name in ['FIRST', 'ANY_VALUE', 'LAST']) {
        final plain = expressionOf('$name(x)') as SqlFunctionCall;
        expect(plain.nulls, SqlNullsOption.none, reason: name);
        expect(plain.arguments.single, isA<SqlColumn>(), reason: name);

        final ignore = expressionOf('$name(x IGNORE NULLS)') as SqlFunctionCall;
        expect(ignore.nulls, SqlNullsOption.ignore, reason: name);
        expect(ignore.arguments.single, isA<SqlColumn>(), reason: name);
      }
    });

    test('the window suffix still applies', () {
      final node =
          expressionOf('FIRST(x IGNORE NULLS) OVER (PARTITION BY y)')
              as SqlFunctionCall;
      expect(node.nulls, SqlNullsOption.ignore);
      expect(node.window, isNotNull);
    });

    test('a second argument falls back to the ordinary call', () {
      final node = expressionOf('any_value(x, true)') as SqlFunctionCall;
      expect(node.arguments, hasLength(2));
      expect(node.arguments.last, isA<SqlBoolean>());
    });
  });

  group('legacy set-operator precedence', () {
    test('the flag puts every set operator on one left-associative level', () {
      const source = 'SELECT 1 UNION SELECT 2 INTERSECT SELECT 3';
      final standard = parseOk(source).ast!.body as SqlSetOperation;
      expect(standard.kind, SqlSetOperationKind.union);
      expect(standard.right, isA<SqlSetOperation>());

      final result = parseSql(
        source,
        flags: const SqlParserFlags(legacySetopsPrecedenceEnabled: true),
      );
      expect(result, isA<Success<ParseError, SqlParsed>>());
      final body = result.valueOrNull!.ast!.body as SqlSetOperation;
      expect(body.kind, SqlSetOperationKind.intersect);
      expect(body.left, isA<SqlSetOperation>());
    });

    test('pipes interleave with the legacy set-operator level', () {
      const flags = SqlParserFlags(legacySetopsPrecedenceEnabled: true);

      final pipedUnion =
          parseSql(
                'SELECT 1 |> SELECT 2 UNION SELECT 3',
                flags: flags,
              ).valueOrNull!.ast!.body
              as SqlSetOperation;
      expect(pipedUnion.kind, SqlSetOperationKind.union);
      expect(pipedUnion.left, isA<SqlPipe>());

      final unionedPipe =
          parseSql(
                'SELECT 1 UNION SELECT 2 |> SELECT 3',
                flags: flags,
              ).valueOrNull!.ast!.body
              as SqlPipe;
      expect(unionedPipe.input, isA<SqlSetOperation>());
    });
  });

  group('pipe pivot and unpivot', () {
    test('PIVOT is a pipe right side', () {
      final pipe =
          parseOk('TABLE t |> PIVOT (sum(a) FOR b IN (1, 2))').ast!.body
              as SqlPipe;
      expect(pipe.operator, isA<SqlPipePivot>());
    });

    test('UNPIVOT is a pipe right side', () {
      final pipe =
          parseOk('TABLE t |> UNPIVOT (val FOR col IN (a, b))').ast!.body
              as SqlPipe;
      expect(pipe.operator, isA<SqlPipeUnpivot>());
    });
  });

  group('interval units and ranges', () {
    test('all twenty multi-unit units parse', () {
      const sources = [
        'INTERVAL 1 NANOSECOND',
        'INTERVAL 1 NANOSECONDS',
        'INTERVAL 1 MICROSECOND',
        'INTERVAL 1 MICROSECONDS',
        'INTERVAL 1 MILLISECOND',
        'INTERVAL 1 MILLISECONDS',
        'INTERVAL 1 SECOND',
        'INTERVAL 1 SECONDS',
        'INTERVAL 1 MINUTE',
        'INTERVAL 1 MINUTES',
        'INTERVAL 1 HOUR',
        'INTERVAL 1 HOURS',
        'INTERVAL 1 DAY',
        'INTERVAL 1 DAYS',
        'INTERVAL 1 WEEK',
        'INTERVAL 1 WEEKS',
        'INTERVAL 1 MONTH',
        'INTERVAL 1 MONTHS',
        'INTERVAL 1 YEAR',
        'INTERVAL 1 YEARS',
      ];
      for (final source in sources) {
        final node = expressionOf(source) as SqlIntervalMulti;
        expect(node.parts, hasLength(1), reason: source);
      }
    });

    test('the six unit-to-unit units parse', () {
      const ranges = {
        "INTERVAL '1-2' YEAR TO MONTH": ('YEAR', 'MONTH'),
        "INTERVAL '1 2' DAY TO HOUR": ('DAY', 'HOUR'),
        "INTERVAL '1 2:3' DAY TO MINUTE": ('DAY', 'MINUTE'),
        "INTERVAL '1 2:3:4' DAY TO SECOND": ('DAY', 'SECOND'),
        "INTERVAL '1:2' HOUR TO MINUTE": ('HOUR', 'MINUTE'),
        "INTERVAL '1:2:3' HOUR TO SECOND": ('HOUR', 'SECOND'),
        "INTERVAL '1:2' MINUTE TO SECOND": ('MINUTE', 'SECOND'),
      };
      for (final entry in ranges.entries) {
        final node = expressionOf(entry.key) as SqlIntervalRange;
        expect(node.fromUnit, entry.value.$1, reason: entry.key);
        expect(node.toUnit, entry.value.$2, reason: entry.key);
      }
    });

    test('the error-capturing multi-unit form parses', () {
      final node = expressionOf('INTERVAL 1 DAY 2 HOURS') as SqlIntervalMulti;
      expect(node.parts, hasLength(2));
      expect(node.parts.last.unit, 'HOURS');
    });

    test('the error-capturing unit-to-unit form keeps the sign', () {
      final node =
          expressionOf("INTERVAL -'178956970-8' YEAR TO MONTH")
              as SqlIntervalRange;
      expect(node.value, "-'178956970-8'");
      expect(node.fromUnit, 'YEAR');
      expect(node.toUnit, 'MONTH');
    });
  });

  group('time-zone type names', () {
    test('withLocalTimeZone and withoutTimeZone', () {
      final local =
          expressionOf('CAST(x AS TIMESTAMP WITH LOCAL TIME ZONE)') as SqlCast;
      expect(local.type.timeZone, SqlTimeZone.local);

      final without =
          expressionOf('CAST(x AS TIMESTAMP WITHOUT TIME ZONE)') as SqlCast;
      expect(without.type.timeZone, SqlTimeZone.without);

      final time =
          expressionOf('CAST(x AS TIME(3) WITHOUT TIME ZONE)') as SqlCast;
      expect(time.type.timeZone, SqlTimeZone.without);
    });
  });

  group('function-table arguments', () {
    test('a named table argument with a name table keeps the legacy call', () {
      final relation =
          selectOfSource(
                'SELECT * FROM F(x => TABLE(t2))',
              ).from!.relations.single
              as SqlTableFunction;
      final argument = relation.arguments.single;
      expect(argument, isA<SqlNamedArgument>());
      final named = argument as SqlNamedArgument;
      expect(named.name, 'x');
      expect(named.value, isA<SqlFunctionCall>());
      expect((named.value as SqlFunctionCall).name.joined, 'TABLE');
    });

    test('a named table argument with a query table', () {
      final relation =
          selectOfSource(
                'SELECT * FROM F(x => TABLE(SELECT 1))',
              ).from!.relations.single
              as SqlTableFunction;
      final named = relation.arguments.single as SqlNamedArgument;
      expect(named.value, isA<SqlTableArgument>());
      expect((named.value as SqlTableArgument).query, isNotNull);
    });

    test('a direct table argument keeps SqlTableArgument', () {
      final relation =
          selectOfSource('SELECT * FROM F(TABLE(t2))').from!.relations.single
              as SqlTableFunction;
      expect(relation.arguments.single, isA<SqlTableArgument>());
    });
  });

  group('collate clause and multipart list', () {
    test('COLLATE takes a multipart name', () {
      final node = expressionOf('a COLLATE a.b.c') as SqlCollate;
      expect(node.collation.joined, 'a.b.c');
    });

    test('pipe DROP takes a multipart identifier list', () {
      final pipe =
          parseOk('SELECT * FROM t |> DROP a.b, c.d').ast!.body as SqlPipe;
      final drop = pipe.operator as SqlPipeDrop;
      expect(drop.names.map((name) => name.joined), ['a.b', 'c.d']);
    });
  });

  group('from, select, relation, and table-function subclauses', () {
    test('FROM takes a relation list, lateral views, and extensions', () {
      final select = selectOfSource(
        'SELECT * FROM a, b LATERAL VIEW explode(c) x AS y',
      );
      expect(select.from!.relations, hasLength(2));
      expect(select.lateralViews, hasLength(1));

      final pivoted = selectOfSource(
        'SELECT * FROM t PIVOT (sum(a) FOR b IN (1))',
      );
      expect(pivoted.from!.relations.single, isA<SqlPivotRelation>());
    });

    test('SELECT takes the quantifier and the item list', () {
      final select = selectOfSource('SELECT DISTINCT a, b FROM t');
      expect(select.quantifier, SqlQuantifier.distinct);
      expect(select.items, hasLength(2));
    });

    test('relation takes LATERAL and extension suffixes', () {
      final lateral = selectOfSource('SELECT * FROM LATERAL t');
      expect(lateral.from!.relations.single, isA<SqlLateralRelation>());

      final joined = selectOfSource('SELECT * FROM a JOIN b ON a.x = b.x');
      expect(joined.from!.relations.single, isA<SqlJoin>());
    });

    test('table function call takes the table-argument list', () {
      final relation =
          selectOfSource(
                'SELECT * FROM F(TABLE(t2) PARTITION BY c)',
              ).from!.relations.single
              as SqlTableFunction;
      final argument = relation.arguments.single as SqlTableArgument;
      expect(argument.partitionBy, hasLength(1));
    });
  });
}
