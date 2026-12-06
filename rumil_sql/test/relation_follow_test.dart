import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

void expectAllParse(List<String> sources) {
  for (final source in sources) {
    final result = parseSql(source);
    expect(result, isA<Success<ParseError, SqlParsed>>(), reason: source);
  }
}

void main() {
  group('relation follow for values', () {
    test('comma, join, ON, USING, and close paren', () {
      expectAllParse([
        'SELECT * FROM values, t',
        'SELECT * FROM values JOIN t ON true',
        'SELECT * FROM values JOIN t USING (a)',
        'SELECT * FROM (SELECT * FROM values)',
      ]);
    });

    test('set operators and the pipe', () {
      expectAllParse([
        'SELECT * FROM values UNION SELECT 1',
        'SELECT * FROM values EXCEPT SELECT 1',
        'SELECT * FROM values INTERSECT SELECT 1',
        'SELECT * FROM values MINUS SELECT 1',
        'SELECT * FROM values |> SELECT *',
      ]);
    });

    test('fromStatement, multi-insert, semicolon, and end of input', () {
      expectAllParse([
        'FROM values SELECT *',
        "FROM values MAP a USING 'cat'",
        "FROM values REDUCE a USING 'cat'",
        'FROM values INSERT INTO t SELECT *',
        'SELECT * FROM values;',
        'SELECT * FROM values',
      ]);
    });
  });

  group('relation follow for the stream fallback', () {
    test('comma, join, ON, USING, and close paren', () {
      expectAllParse([
        'SELECT * FROM stream, t',
        'SELECT * FROM stream JOIN t ON true',
        'SELECT * FROM stream JOIN t USING (a)',
        'SELECT * FROM (SELECT * FROM stream)',
      ]);
    });

    test('set operators and the pipe', () {
      expectAllParse([
        'SELECT * FROM stream UNION SELECT 1',
        'SELECT * FROM stream EXCEPT SELECT 1',
        'SELECT * FROM stream INTERSECT SELECT 1',
        'SELECT * FROM stream MINUS SELECT 1',
        'SELECT * FROM stream |> SELECT *',
      ]);
    });

    test('fromStatement, multi-insert, semicolon, and end of input', () {
      expectAllParse([
        'FROM stream SELECT *',
        'FROM stream INSERT INTO t SELECT *',
        'SELECT * FROM stream;',
        'SELECT * FROM stream',
      ]);
    });
  });
}
