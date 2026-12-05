import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

/// Parse [source] and assert a `Partial` whose green tree is lossless.
SqlParsed parsePartial(String source) {
  final result = parseSql(source);
  expect(result, isA<Partial<ParseError, SqlParsed>>(), reason: '$result');
  final parsed = result.valueOrNull!;
  expect(GreenNodeOps.toSource(parsed.green), source);
  expect(parsed.errors, isNotEmpty);
  expect(parsed.ast, isNull, reason: 'a partial tree must not lower');
  return parsed;
}

int firstErrorOffset(SqlParsed parsed) {
  final errors = parsed.errors;
  final error = errors.first;
  return switch (error) {
    Unexpected(:final location) => location.offset,
    EndOfInput(:final location) => location.offset,
    CustomError(:final location) => location.offset,
  };
}

void main() {
  group('missing closers', () {
    test('a missing parenthesis becomes a zero-width placeholder', () {
      final parsed = parsePartial('SELECT (a');
      expect(firstErrorOffset(parsed), 9);
      expect(parsed.errors.first, isA<EndOfInput>());
    });

    test('a missing function-call parenthesis', () {
      final parsed = parsePartial('SELECT f(a');
      expect(firstErrorOffset(parsed), 10);
    });

    test('a missing subquery parenthesis', () {
      final parsed = parsePartial('SELECT a FROM (SELECT b FROM t');
      expect(parsed.errors, isNotEmpty);
    });

    test('an inserted closer turns the same input into a success', () {
      expect(parseSql('SELECT (a)').isSuccess, isTrue);
    });
  });

  group('missing and stray elements', () {
    test('a missing first select item', () {
      final parsed = parsePartial('SELECT , a FROM t');
      // The gap is reported where the missing item belongs: right after the
      // SELECT token, before the trivia that precedes the comma.
      expect(firstErrorOffset(parsed), 6);
      // The clause structure after the gap is preserved.
      final statement = parsed.green;
      expect(GreenNodeOps.toSource(statement), 'SELECT , a FROM t');
    });

    test('a missing expression after an operator leaves the operator', () {
      final parsed = parsePartial('SELECT a + , b FROM t');
      expect(firstErrorOffset(parsed), 8);
    });

    test('a trailing comma at end of input', () {
      final parsed = parsePartial('SELECT a,');
      expect(firstErrorOffset(parsed), 9);
    });

    test('a trailing comma in a function argument list', () {
      final parsed = parsePartial('SELECT f(a, )');
      expect(firstErrorOffset(parsed), 11);
    });

    test('a dangling from clause', () {
      final parsed = parsePartial('SELECT a FROM');
      // The dangling clause is consumed by the statement-level recovery.
      expect(firstErrorOffset(parsed), 8);
    });

    test('a dangling where clause', () {
      final parsed = parsePartial('SELECT a FROM t WHERE');
      expect(firstErrorOffset(parsed), 15);
    });

    test('an extra alias word', () {
      final parsed = parsePartial('SELECT a b c FROM t');
      expect(firstErrorOffset(parsed), 10);
    });

    test('a second statement after the semicolon', () {
      final parsed = parsePartial('SELECT 1;;');
      expect(firstErrorOffset(parsed), 9);
    });

    test('a select with no items at all', () {
      final parsed = parsePartial('SELECT');
      expect(firstErrorOffset(parsed), 6);
    });
  });

  group('failures', () {
    test('empty input fails', () {
      final result = parseSql('');
      expect(result, isA<Failure<ParseError, SqlParsed>>());
      expect((result as Failure<ParseError, SqlParsed>).furthest.offset, 0);
    });

    test('an unknown leading word fails', () {
      final result = parseSql('SELEC 1');
      expect(result, isA<Failure<ParseError, SqlParsed>>());
      expect((result as Failure<ParseError, SqlParsed>).furthest.offset, 5);
    });

    test('a statement that is not a select fails', () {
      expect(parseSql('1 + 1'), isA<Failure<ParseError, SqlParsed>>());
    });
  });

  group('recovery boundaries', () {
    test('a bad item stops at the next clause keyword', () {
      final parsed = parsePartial('SELECT 1 + * , a FROM t');
      final recovered = parsed.errors.first;
      expect(recovered, isA<CustomError>());
      expect((recovered as CustomError).message, contains('*'));
    });

    test('an unexpected region keeps its text', () {
      const source = 'SELECT a FROM t WHERE a + , b';
      final parsed = parsePartial(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
    });

    test('a recovered tree exposes offsets over the region', () {
      const source = 'SELECT a FROM t WHERE a + , b';
      final parsed = parsePartial(source);
      final regions = parsed.red.descendants.where((n) => n.isUnexpected);
      expect(regions, isNotEmpty);
      final region = regions.first;
      expect(region.offset, greaterThanOrEqualTo(0));
      expect(region.endOffset, lessThanOrEqualTo(source.length));
      expect(region.text, source.substring(region.offset, region.endOffset));
    });
  });
}
