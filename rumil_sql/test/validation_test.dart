import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

/// One invalid statement and a valid counterpart in the same category.
final class Pair {
  const Pair(this.invalid, this.valid);

  final String invalid;
  final String valid;
}

const List<Pair> pairs = [
  Pair("SELECT date '2016-33-11'", "SELECT date '2016-03-11'"),
  Pair("SELECT time '24:00:00'", "SELECT time '23:59:59'"),
  Pair(
    "SELECT timestamp '2016-33-11 20:54:00.000'",
    "SELECT timestamp '2016-03-11 20:54:00.000'",
  ),
  Pair(
    'SELECT interval 4 month 2 weeks 3 microseconds',
    'SELECT interval 4 months 2 years',
  ),
  Pair(
    "SELECT interval '20 15:40:32.99899999' day to hour",
    "SELECT interval '20 15:40:32.99899999' day to second",
  ),
  Pair('SELECT 128Y', 'SELECT 127Y'),
  Pair('SELECT 9223372036854775808L', 'SELECT 9223372036854775807L'),
  Pair('SELECT 1.20E-38BD', 'SELECT 1.20E-28BD'),
  Pair(
    'SELECT * FROM VALUES ("one", 2.0), ("two") AS data(a, b)',
    'SELECT * FROM VALUES ("one", 2.0), ("two", 3.0) AS data(a, b)',
  ),
  Pair("SELECT CAST('a' AS CHAR)", "SELECT CAST('a' AS VARCHAR(10))"),
  Pair('SELECT CAST(1 AS badtype)', 'SELECT CAST(1 AS DECIMAL(10,2))'),
  Pair(
    'SELECT * FROM t1 NATURAL JOIN LATERAL (SELECT 1)',
    'SELECT * FROM t1 CROSS JOIN LATERAL (SELECT 1)',
  ),
  Pair(
    'SELECT * FROM t1 JOIN LATERAL (SELECT 1) USING (c2)',
    'SELECT * FROM t1 JOIN LATERAL (SELECT 1) ON c2 = 1',
  ),
  Pair(
    "SELECT IDENTIFIER('c 1') FROM VALUES(1) AS T(`c 1`)",
    "SELECT IDENTIFIER('`c 1`') FROM VALUES(1) AS T(`c 1`)",
  ),
  Pair(
    "SELECT IDENTIFIER('') FROM VALUES(1) AS T(``)",
    "SELECT IDENTIFIER('``') FROM VALUES(1) AS T(``)",
  ),
  Pair(
    "SELECT IDENTIFIER((SELECT 'col1', 'col2')) FROM VALUES(1, 2)",
    "SELECT IDENTIFIER((SELECT 'col1')) FROM VALUES(1)",
  ),
  Pair(
    "SELECT /*+ IDENTIFIER('BROADCAST')(t) */ * FROM t",
    'SELECT /*+ BROADCAST(t) */ * FROM t',
  ),
  Pair(
    "SELECT dateadd('MICROSECOND', 1001, timestamp'2022-02-25 01:02:03.123')",
    "SELECT dateadd(MICROSECOND, 1001, timestamp'2022-02-25 01:02:03.123')",
  ),
  Pair('SELECT 1 /*', 'SELECT 1 /* closed */'),
  Pair('SELECT 1 /* /* nested */', 'SELECT 1 /* closed */'),
];

void main() {
  group('validation pairs', () {
    for (final pair in pairs) {
      test('rejects ${pair.invalid} and accepts ${pair.valid}', () {
        final rejected = parseSql(pair.invalid);
        expect(
          rejected,
          isNot(isA<Success<ParseError, SqlParsed>>()),
          reason: 'Spark rejects ${pair.invalid}',
        );
        final errors = switch (rejected) {
          Failure(:final errorThunk) => errorThunk(),
          Partial(:final errorThunk) => errorThunk(),
          _ => const <ParseError>[],
        };
        expect(errors, isNotEmpty);
        expect(
          errors.any((error) => error.location.offset > 0),
          isTrue,
          reason: 'the failure must be located at the offending token',
        );

        final accepted = parseSql(pair.valid);
        expect(
          accepted,
          isA<Success<ParseError, SqlParsed>>(),
          reason: 'Spark accepts ${pair.valid}',
        );
      });
    }
  });
}
