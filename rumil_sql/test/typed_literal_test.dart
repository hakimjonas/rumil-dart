import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExpression expression(String source) => onlyExpression('SELECT $source');

SqlType castType(String source) {
  final node = onlyExpression('SELECT $source');
  expect(node, isA<SqlCast>(), reason: source);
  return (node as SqlCast).type;
}

void main() {
  group('typed date/time literals', () {
    test('all five kinds lower to SqlTypedLiteral', () {
      final cases = <String, SqlTypedLiteralKind>{
        "DATE '2016-03-12'": SqlTypedLiteralKind.date,
        "TIME '12:30'": SqlTypedLiteralKind.time,
        "TIMESTAMP '2016-03-11 20:54:00.000'": SqlTypedLiteralKind.timestamp,
        "TIMESTAMP_LTZ '2016-03-11 20:54:00.000'":
            SqlTypedLiteralKind.timestampLtz,
        "TIMESTAMP_NTZ '2016-03-11 20:54:00.000'":
            SqlTypedLiteralKind.timestampNtz,
      };
      for (final entry in cases.entries) {
        final node = expression(entry.key);
        expect(node, isA<SqlTypedLiteral>(), reason: entry.key);
        final literal = node as SqlTypedLiteral;
        expect(literal.kind, entry.value);
        expect(literal.raw, entry.key);
      }
    });

    test('the string is decoded and the raw text is preserved', () {
      final node = expression("DATE '2019-01-01\\t'") as SqlTypedLiteral;
      expect(node.value, '2019-01-01\t');
      expect(node.raw, "DATE '2019-01-01\\t'");
    });

    test('a missing string is a column, not a typed literal', () {
      final node = expression('date');
      expect(node, isA<SqlColumn>());
      expect((node as SqlColumn).name.joined, 'date');
    });

    test('a second string is not part of the literal', () {
      final result = parseSql("SELECT DATE '2020-01-01' '2020-01-02'");
      expect(result.isSuccess, isFalse);
    });
  });

  group('interval literals', () {
    test('year to month range', () {
      final node =
          expression("INTERVAL '1-2' YEAR TO MONTH") as SqlIntervalRange;
      expect(node.value, "'1-2'");
      expect(node.fromUnit, 'YEAR');
      expect(node.toUnit, 'MONTH');
    });

    test('multi-unit list', () {
      final node = expression('INTERVAL 3 YEAR 1 MONTH') as SqlIntervalMulti;
      expect(node.parts, hasLength(2));
      expect(node.parts[0].value, '3');
      expect(node.parts[0].unit, 'YEAR');
      expect(node.parts[1].value, '1');
      expect(node.parts[1].unit, 'MONTH');
    });

    test('a signed string value', () {
      final node =
          expression("INTERVAL -'10.123456' SECOND") as SqlIntervalMulti;
      expect(node.parts.single.value, "-'10.123456'");
      expect(node.parts.single.unit, 'SECOND');
    });

    test('day to second range', () {
      final node =
          expression("INTERVAL '3 00:00:01' DAY TO SECOND") as SqlIntervalRange;
      expect(node.value, "'3 00:00:01'");
      expect(node.fromUnit, 'DAY');
      expect(node.toUnit, 'SECOND');
    });

    test('single day value', () {
      final node = expression("INTERVAL '1' DAY") as SqlIntervalMulti;
      expect(node.parts.single.value, "'1'");
      expect(node.parts.single.unit, 'DAY');
    });

    test('a single string is a typed interval literal', () {
      for (final source in [
        "INTERVAL '2 seconds'",
        "INTERVAL '1 day'",
        "INTERVAL '-1 year 1 month'",
        "INTERVAL '-1 day 1 hour -1 minute 1 second'",
        "INTERVAL 'interval 3 year 1 month'",
        "INTERVAL '3 year 1 month'",
        "INTERVAL 'interval 2 weeks 2 days 1 hour 3 minutes 2 seconds "
            "100 millisecond 200 microseconds'",
        "INTERVAL '2 weeks 2 days 1 hour 3 minutes 2 seconds "
            "100 millisecond 200 microseconds'",
        "INTERVAL '23 days'",
      ]) {
        final node = expression(source) as SqlTypedLiteral;
        expect(node.kind, SqlTypedLiteralKind.interval, reason: source);
        expect(node.raw, source);
      }
    });

    test('a string unit form stays the unquoted interval', () {
      final node = expression("INTERVAL '2' YEAR") as SqlIntervalMulti;
      expect(node.parts.single.value, "'2'");
      expect(node.parts.single.unit, 'YEAR');
    });

    test('signed single-string intervals', () {
      final plus = expression("+INTERVAL '1 day'") as SqlUnary;
      expect(plus.operator, '+');
      expect(plus.operand, isA<SqlTypedLiteral>());
      final minus = expression("-INTERVAL '-1 year 1 month'") as SqlUnary;
      expect(minus.operator, '-');
      expect(
        (minus.operand as SqlTypedLiteral).kind,
        SqlTypedLiteralKind.interval,
      );
    });

    test('a single-string interval inside typeof', () {
      final call = expression("typeof(interval '23 days')") as SqlFunctionCall;
      expect(call.arguments.single, isA<SqlTypedLiteral>());
    });

    test('invalid and mixed single strings reject', () {
      expectRejected("SELECT INTERVAL 'abc'");
      expectRejected("SELECT INTERVAL '3 month 1 hour'");
      expectRejected("SELECT INTERVAL ''");
    });

    test('the whitespace forms accept', () {
      for (final source in [
        "INTERVAL '\\t interval 1 day'",
        "INTERVAL 'interval \\t 1\\tday'",
        "INTERVAL 'interval\\t1\\tday'",
      ]) {
        expect(expression(source), isA<SqlTypedLiteral>(), reason: source);
      }
    });

    test('the single-string forms round-trip', () {
      for (final source in [
        "SELECT INTERVAL '2 seconds'",
        "SELECT -INTERVAL '-1 year 1 month'",
        "SELECT typeof(interval '23 days')",
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });
  });

  group('type forms', () {
    test('interval year to month', () {
      final type = castType('CAST(x AS INTERVAL YEAR TO MONTH)');
      expect(type.name, 'INTERVAL');
      expect(type.intervalFrom, 'YEAR');
      expect(type.intervalTo, 'MONTH');
    });

    test('timestamp without time zone', () {
      final type = castType('CAST(x AS TIMESTAMP WITHOUT TIME ZONE)');
      expect(type.name, 'TIMESTAMP');
      expect(type.timeZone, SqlTimeZone.without);
    });

    test('timestamp with local time zone', () {
      final type = castType('CAST(x AS TIMESTAMP WITH LOCAL TIME ZONE)');
      expect(type.timeZone, SqlTimeZone.local);
    });

    test('time precision and time zone', () {
      final type = castType('CAST(x AS TIME(3) WITHOUT TIME ZONE)');
      expect(type.name, 'TIME');
      expect(type.timePrecision, 3);
      expect(type.timeZone, SqlTimeZone.without);
    });

    test('date and generic types still work', () {
      expect(castType('CAST(x AS DATE)').name, 'DATE');
      final decimal = castType('CAST(x AS DECIMAL(10, 2))');
      expect(decimal.name, 'DECIMAL');
      expect(decimal.parameters, [10, 2]);
    });

    test('a double-colon cast accepts the same type forms', () {
      final parsed = parseOk('SELECT x::TIME(3) WITHOUT TIME ZONE FROM t');
      final item = parsed.ast!.select.items.single as SqlExpressionItem;
      final cast = item.expression as SqlCast;
      expect(cast.type.name, 'TIME');
      expect(cast.type.timePrecision, 3);
      expect(cast.type.timeZone, SqlTimeZone.without);
    });
  });

  group('identifiers still parse as names', () {
    test('date, interval, and date(x)', () {
      expect(expression('date'), isA<SqlColumn>());
      expect(expression('interval'), isA<SqlColumn>());
      final call = expression('date(x)');
      expect(call, isA<SqlFunctionCall>());
      expect((call as SqlFunctionCall).name.joined, 'date');
    });

    test('from a table', () {
      expect(parseOk('SELECT date FROM t').ast!.select.items, hasLength(1));
      expect(parseOk('SELECT interval FROM t').ast!.select.items, hasLength(1));
      expect(parseOk('SELECT date(x) FROM t').ast!.select.items, hasLength(1));
    });
  });
}
