import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import '../tool/partial_reason.dart';

PartialReason reasonFor(String source) {
  final result = parseSql(source);
  expect(result, isA<Partial<ParseError, SqlParsed>>(), reason: '$result');
  final parsed = result.valueOrNull!;
  expect(parsed.ast, isNull);
  return labelPartial(parsed);
}

void main() {
  test('a trailing comma labels the missing select item', () {
    final reason = reasonFor('SELECT a,');
    expect(reason.construct, 'selectItem');
    expect(reason.expected, 'expression');
    expect(reason.label, 'selectItem: expression');
  });

  test('a dangling WHERE labels the where clause', () {
    final reason = reasonFor('SELECT a FROM t WHERE');
    expect(reason.construct, 'whereClause');
    expect(reason.expected, 'expression');
  });

  test('a dangling JOIN labels the from clause', () {
    final reason = reasonFor('SELECT * FROM t JOIN');
    expect(reason.construct, 'fromClause');
    expect(reason.expected, 'join criteria');
  });

  test('an unclosed OVER labels the window specification', () {
    final reason = reasonFor('SELECT sum(x) OVER (PARTITION BY a');
    expect(reason.construct, 'windowSpec');
    expect(reason.expected, ')');
    expect(reason.endOfInput, isTrue);
  });

  test('a trailing LIMIT labels the limit clause', () {
    final reason = reasonFor('SELECT a FROM t LIMIT');
    expect(reason.construct, 'limitClause');
    expect(reason.expected, 'expression');
  });

  test('a typed literal labels the select item and alias boundary', () {
    final reason = reasonFor("SELECT DATE '2020-01-01' AS d FROM t");
    expect(reason.construct, 'selectItem');
    expect(reason.expected, 'alias/end');
  });

  test('the label carries both parts', () {
    final reason = reasonFor('SELECT a FROM t GROUP BY');
    expect(reason.construct, 'groupByClause');
    expect(reason.expected, 'expression');
    expect(reason.label, 'groupByClause: expression');
    expect(reason.toJson(), containsPair('construct', 'groupByClause'));
  });
}
