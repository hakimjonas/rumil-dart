import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

/// Parse [source] and assert a `Success` that round-trips exactly.
SqlParsed parseOk(String source) {
  final result = parseSql(source);
  expect(result, isA<Success<ParseError, SqlParsed>>(), reason: '$result');
  final parsed = result.valueOrNull!;
  expect(GreenNodeOps.toSource(parsed.green), source);
  expect(parsed.errors, isEmpty);
  expect(
    parsed.ast != null ||
        parsed.ddl != null ||
        parsed.dml != null ||
        parsed.metadata != null,
    isTrue,
    reason: 'lowering produced no statement',
  );
  return parsed;
}

/// The single item of a one-item select, as an expression.
SqlExpression onlyExpression(String source) {
  final parsed = parseOk(source);
  final items = parsed.ast!.select.items;
  expect(items, hasLength(1));
  final item = items.single;
  expect(item, isA<SqlExpressionItem>());
  return (item as SqlExpressionItem).expression;
}

/// The first select item's expression.
SqlExpression firstExpression(SqlSelect statement) {
  final item = statement.items.first;
  expect(item, isA<SqlExpressionItem>());
  return (item as SqlExpressionItem).expression;
}

/// A test-only view of a query body as a SELECT.
extension QueryTestView on SqlQuery {
  /// The body, cast to [SqlSelect].
  SqlSelect get select => body as SqlSelect;
}

/// The body of a parsed query as a SELECT.
SqlSelect selectOf(SqlParsed parsed) => parsed.ast!.select;

/// Parse [source] and assert a rejection with at least one located error.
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
