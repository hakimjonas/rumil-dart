import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExtract extractOf(String source, [String? field, String? sourceText]) {
  final expression = onlyExpression(source);
  expect(expression, isA<SqlExtract>(), reason: source);
  final extract = expression as SqlExtract;
  if (field != null) expect(extract.field, field, reason: source);
  if (sourceText != null) {
    expect(
      (extract.source as SqlColumn).name.joined,
      sourceText,
      reason: source,
    );
  }
  return extract;
}

void main() {
  group('units', () {
    const units = [
      'year',
      'y',
      'yrs',
      'years',
      'yr',
      'quarter',
      'qtr',
      'month',
      'mon',
      'mons',
      'months',
      'week',
      'w',
      'weeks',
      'day',
      'd',
      'days',
      'dayofweek',
      'dow',
      'dayofweek_iso',
      'dow_iso',
      'doy',
      'hour',
      'h',
      'hours',
      'hr',
      'hrs',
      'minute',
      'm',
      'min',
      'mins',
      'minutes',
      'second',
      's',
      'sec',
      'secs',
      'seconds',
      'millisecond',
      'ms',
      'microsecond',
      'us',
      'epoch',
      'yearofweek',
      'not_supported',
    ];

    for (final unit in units) {
      test('EXTRACT($unit FROM c)', () {
        final extract = extractOf('SELECT EXTRACT($unit FROM c)', unit, 'c');
        expect(extract.toString(), contains('EXTRACT($unit FROM'));
      });
    }

    test('the field preserves its case', () {
      expect(extractOf('SELECT EXTRACT(YEAR FROM c)').field, 'YEAR');
      expect(extractOf('SELECT EXTRACT(Year FROM c)').field, 'Year');
    });

    test('a backticked field is decoded', () {
      expect(extractOf('SELECT EXTRACT(`from` FROM c)').field, 'from');
    });

    test('a strict non-reserved word is a field', () {
      expect(extractOf('SELECT EXTRACT(join FROM c)').field, 'join');
    });
  });

  group('sources', () {
    test('a column', () {
      extractOf('SELECT EXTRACT(year FROM c)', 'year', 'c');
    });

    test('a date literal', () {
      final extract = extractOf("SELECT EXTRACT(year FROM date '2016-03-11')");
      expect(extract.source, isA<SqlTypedLiteral>());
    });

    test('a timestamp literal', () {
      final extract = extractOf(
        "SELECT EXTRACT(hour FROM timestamp '2016-03-11 20:54:00')",
      );
      expect(extract.source, isA<SqlTypedLiteral>());
    });

    test('an interval range', () {
      final extract = extractOf(
        "SELECT EXTRACT(second FROM interval '2-1' YEAR TO MONTH)",
      );
      expect(extract.source, isA<SqlIntervalRange>());
    });

    test('a negated interval', () {
      final extract = extractOf(
        "SELECT EXTRACT(YEAR FROM -interval '2-1' YEAR TO MONTH)",
      );
      expect(extract.source, isA<SqlUnary>());
    });

    test('a cast', () {
      final extract = extractOf('SELECT EXTRACT(year FROM c::date)');
      expect(extract.source, isA<SqlCast>());
    });

    test('arithmetic', () {
      final extract = extractOf('SELECT EXTRACT(day FROM c - j)');
      expect(extract.source, isA<SqlBinary>());
    });

    test('a function call', () {
      final extract = extractOf(
        'SELECT EXTRACT(month FROM to_timestamp(c) - i)',
      );
      expect(extract.source, isA<SqlBinary>());
    });

    test('the extraction nests in arithmetic', () {
      final binary =
          onlyExpression('SELECT EXTRACT(year FROM c) + 1') as SqlBinary;
      expect(binary.left, isA<SqlExtract>());
      expect(binary.right, isA<SqlNumber>());
    });
  });

  group('function forms', () {
    test('extract(a, b) stays a function call', () {
      final call = onlyExpression('SELECT extract(a, b)') as SqlFunctionCall;
      expect(call.name.joined, 'extract');
      expect(call.arguments, hasLength(2));
    });

    test("extract('year', c) stays a function call", () {
      final call =
          onlyExpression("SELECT extract('year', c)") as SqlFunctionCall;
      expect(call.name.joined, 'extract');
      expect(call.arguments.first, isA<SqlString>());
    });

    test('EXTRACT() and EXTRACT(x) are function calls', () {
      // Spark's grammar admits the extract function name; only the
      // FROM-separated form is the SQL extract expression.
      expect(onlyExpression('SELECT EXTRACT()'), isA<SqlFunctionCall>());
      expect(onlyExpression('SELECT EXTRACT(year)'), isA<SqlFunctionCall>());
    });
  });

  group('clause positions', () {
    test('WHERE', () {
      final where =
          parseOk(
                'SELECT 1 FROM t WHERE EXTRACT(year FROM c) = 2020',
              ).ast!.select.where!
              as SqlBinary;
      expect(where.left, isA<SqlExtract>());
    });

    test('GROUP BY and HAVING', () {
      final select =
          parseOk(
            'SELECT EXTRACT(year FROM c) FROM t '
            'GROUP BY EXTRACT(year FROM c) '
            'HAVING EXTRACT(year FROM c) > 2000',
          ).ast!.select;
      expect(
        (select.groupBy.single as SqlGroupingExpression).expression,
        isA<SqlExtract>(),
      );
      expect(select.having, isA<SqlBinary>());
    });

    test('ORDER BY', () {
      final query =
          parseOk('SELECT a FROM t ORDER BY EXTRACT(year FROM c)').ast!;
      expect(query.orderBy.single.expression, isA<SqlExtract>());
    });

    test('a function argument', () {
      final call =
          onlyExpression('SELECT f(EXTRACT(year FROM c))') as SqlFunctionCall;
      expect(call.arguments.single, isA<SqlExtract>());
    });

    test('a VALUES row', () {
      final body = parseOk('VALUES (EXTRACT(year FROM c))').ast!.body;
      final inline = body as SqlInlineTableQuery;
      expect(inline.rows.single.single, isA<SqlExtract>());
    });

    test('a subquery select list', () {
      final subquery =
          parseOk(
                'SELECT * FROM (SELECT EXTRACT(year FROM c)) t',
              ).ast!.select.from!.relations.single
              as SqlSubquery;
      final select = subquery.query.body as SqlSelect;
      expect(
        (select.items.single as SqlExpressionItem).expression,
        isA<SqlExtract>(),
      );
    });

    test('a pipe select', () {
      final parsed = parseOk('table t |> select extract(year from c)');
      final pipe = parsed.ast!.body as SqlPipe;
      final operator = pipe.operator as SqlPipeSelect;
      final item = operator.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlExtract>());
    });
  });

  group('rejections', () {
    test('a number or string field', () {
      expectRejected('SELECT EXTRACT(1 FROM c)');
      expectRejected("SELECT EXTRACT('year' FROM c)");
    });

    test('a missing source or FROM', () {
      expectRejected('SELECT EXTRACT(year FROM)');
      expectRejected('SELECT EXTRACT(FROM c)');
    });

    test('a missing closing parenthesis', () {
      expectRejected('SELECT EXTRACT(year FROM c');
    });
  });

  group('keyword fields', () {
    test('a clause keyword is an identifier in the default mode', () {
      for (final field in [
        'select',
        'from',
        'where',
        'group',
        'having',
        'order',
        'limit',
        'offset',
        'window',
        'qualify',
        'cluster',
        'distribute',
        'sort',
        'minus',
      ]) {
        expect(extractOf('SELECT EXTRACT($field FROM c)').field, field);
      }
    });

    test('EXTRACT(from FROM c) parses', () {
      expect(extractOf('SELECT EXTRACT(from FROM c)').field, 'from');
      expect(extractOf('SELECT EXTRACT(select FROM c)').field, 'select');
    });
  });

  group('round-trip', () {
    test('the extract forms', () {
      const source =
          'SELECT EXTRACT(year FROM c), extract(day from c - j), '
          "extract(second FROM interval '2-1' YEAR TO MONTH), "
          'extract(`from` FROM c)';
      final parsed = parseOk(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
    });
  });
}
