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

String causeFor(String source) => reasonFor(source).cause;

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

  test('a typed literal cause survives a trailing operator', () {
    final reason = reasonFor("SELECT DATE '2020-01-01' +");
    expect(reason.construct, 'selectItem');
    expect(reason.cause, 'typed literal');
  });

  test('the label carries both parts', () {
    final reason = reasonFor('SELECT a FROM t GROUP BY');
    expect(reason.construct, 'groupByClause');
    expect(reason.expected, 'expression');
    expect(reason.label, 'groupByClause: expression');
    expect(reason.toJson(), containsPair('construct', 'groupByClause'));
  });

  test('a subscript is named instead of the closer', () {
    expect(causeFor('select array(1, 2, 3)[5]'), 'subscript');
    expect(causeFor('select a, b[0] from data'), 'subscript');
  });

  test('a hex literal is named instead of the closer', () {
    expect(causeFor("SELECT array(X'', X'4561', X'')"), 'hex/binary');
    expect(causeFor("SELECT X''"), 'hex/binary');
  });

  test('an interval type is named from the backward window', () {
    expect(causeFor('SELECT CAST(x AS INTERVAL YEAR TO)'), 'interval');
  });

  test('an inline table is named instead of relation', () {
    expect(causeFor('SELECT * FROM VALUES(1) AS t(id)'), 'inline table');
    expect(
      causeFor('select array_compact(id) from values (1) as t(id)'),
      'inline table',
    );
  });

  test('EXISTS is named as a subquery', () {
    expect(causeFor('SELECT * FROM t WHERE EXISTS (SELECT 1)'), 'subquery');
    expect(
      causeFor('select * from values (1) where exists (select 1)'),
      'subquery',
    );
  });

  test('a shift is named instead of expression', () {
    expect(causeFor('SELECT 20181117 >> 2'), 'shift');
  });

  test('hex takes precedence over the enclosing function name', () {
    // Syntax markers run before function names, so this is hex, not
    // named_struct. The precedence is documented in CONFORMANCE.md.
    expect(
      causeFor("SELECT to_csv(named_struct('n', 1, X'00'))"),
      'hex/binary',
    );
  });

  test('WITHIN GROUP is named as a cause', () {
    expect(
      causeFor('select listagg(c1) WITHIN GROUP (ORDER BY c1) from t'),
      'WITHIN GROUP',
    );
  });

  test('ILIKE is named as a cause', () {
    expect(
      causeFor("select company from t where company ILIKE ALL ('%x%')"),
      'ILIKE',
    );
  });

  test('EXTRACT is named as a cause', () {
    expect(causeFor('select extract(year from c) from t'), 'EXTRACT');
  });

  test('a WITH failure is labelled CTE', () {
    final result = parseSql('WITH t AS (SELECT 1) SELECT * FROM t');
    expect(result, isA<Failure<ParseError, SqlParsed>>());
    final reason = labelFailure(
      SqlStatementClass.withCte,
      result as Failure<ParseError, SqlParsed>,
    );
    expect(reason.keyword, 'CTE');
    expect(reason.error, contains('keyword'));
  });
}
