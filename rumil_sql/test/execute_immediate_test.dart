import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExecuteImmediate executeOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  expect(parsed.metadata, isA<SqlExecuteImmediate>(), reason: source);
  return parsed.metadata! as SqlExecuteImmediate;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('EXECUTE IMMEDIATE', () {
    test('a plain query string', () {
      final execute = executeOf(
        "EXECUTE IMMEDIATE 'SET spark.sql.ansi.enabled=true'",
      );
      expect(execute.query, isA<SqlString>());
      expect(
        (execute.query as SqlString).value,
        'SET spark.sql.ansi.enabled=true',
      );
      expect(execute.into, isEmpty);
      expect(execute.arguments, isEmpty);
    });

    test('a variable query string', () {
      final execute = executeOf('EXECUTE IMMEDIATE sql_string');
      expect(execute.query, isA<SqlColumn>());
      expect((execute.query as SqlColumn).name.joined, 'sql_string');
    });

    test('USING with a parenthesized argument list', () {
      final execute = executeOf(
        "EXECUTE IMMEDIATE 'SELECT * from tbl_view where name = ? or name = ?' "
        "USING (a, 'name2')",
      );
      expect(execute.arguments, hasLength(2));
      expect(execute.arguments[0].alias, isNull);
      expect(execute.arguments[1].alias, isNull);
      expect(execute.arguments[1].expression, isA<SqlString>());
    });

    test('USING with named arguments', () {
      final execute = executeOf(
        'EXECUTE IMMEDIATE sql_string USING 40 as second, \'name7\' as first',
      );
      expect(execute.arguments, hasLength(2));
      expect(execute.arguments[0].alias, 'second');
      expect(execute.arguments[0].expression, isA<SqlNumber>());
      expect(execute.arguments[1].alias, 'first');
    });

    test('INTO with one target and USING', () {
      final execute = executeOf(
        "EXECUTE IMMEDIATE sql_string INTO res_id USING 'name7' as first",
      );
      expect(execute.into, hasLength(1));
      expect(execute.into.single.joined, 'res_id');
      expect(execute.arguments.single.alias, 'first');
    });

    test('INTO with two targets', () {
      final execute = executeOf(
        'EXECUTE IMMEDIATE sql_string INTO a, b USING 10',
      );
      expect(execute.into, hasLength(2));
      expect(execute.into[0].joined, 'a');
      expect(execute.into[1].joined, 'b');
      expect(execute.arguments.single.alias, isNull);
    });

    test('a mixed named and positional USING argument list stays accepted', () {
      final execute = executeOf(
        'EXECUTE IMMEDIATE sql_string USING 1, 2 as second',
      );
      expect(execute.arguments, hasLength(2));
      expect(execute.arguments[0].alias, isNull);
      expect(execute.arguments[1].alias, 'second');
    });

    test('duplicate USING aliases reject', () {
      expectNotSuccess(
        'EXECUTE IMMEDIATE sql_string USING 10 as first, 20 as first',
      );
    });

    test('parentheses in INTO reject', () {
      expectNotSuccess('EXECUTE IMMEDIATE sql_string INTO (a, b) USING 10');
    });

    test('a missing query expression rejects', () {
      expectNotSuccess('EXECUTE IMMEDIATE');
      expectNotSuccess('EXECUTE IMMEDIATE USING 1');
    });

    test('EXPLAIN wraps EXECUTE IMMEDIATE', () {
      final parsed = parseOk('EXPLAIN EXECUTE IMMEDIATE sql_string');
      final explain = parsed.metadata! as SqlExplain;
      expect(explain.statement, isA<SqlExecuteImmediate>());
    });
  });
}
