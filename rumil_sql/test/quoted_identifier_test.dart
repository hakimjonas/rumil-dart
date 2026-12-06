import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:rumil_sql/src/lower.dart';
import 'package:rumil_sql/src/params.dart';
import 'package:rumil_sql/src/query.dart';
import 'package:test/test.dart';

import 'helpers.dart';

bool parsesWith(SqlParserFlags flags, String source) =>
    SqlGrammar(SqlDialect.spark, flags: flags).document.run(source)
        is Success<ParseError, SqlGreen>;

bool rejectsByDefault(String source) =>
    parseSql(source) is! Success<ParseError, SqlParsed>;

String? aliasOfWith(SqlParserFlags flags, String source) {
  final result = SqlGrammar(
    SqlDialect.spark,
    flags: flags,
  ).document.run(source);
  expect(result, isA<Success<ParseError, SqlGreen>>(), reason: source);
  final query = lowerDocument(
    (result as Success<ParseError, SqlGreen>).value,
    SqlDialect.spark,
  );
  final select = query!.body as SqlSelect;
  return select.from!.relations.single.alias?.name;
}

void main() {
  group('quoted identifiers', () {
    test('a backticked name is a strict identifier', () {
      final table = relationOf('SELECT * FROM t AS `x`');
      expect(table.alias!.name, 'x');
    });

    test('a backticked keyword is still an implicit alias', () {
      final table = relationOf('SELECT * FROM t `select`');
      expect(table.alias!.name, 'select');
    });

    test('the IDENTIFIER literal is a strict identifier', () {
      final table = relationOf("SELECT * FROM t AS IDENTIFIER('x')");
      expect(table.alias!.name, 'x');
    });

    test('a double-quoted name rejects by default', () {
      expect(rejectsByDefault('SELECT * FROM t AS "x"'), isTrue);
      expect(rejectsByDefault('USE SCHEMA "not_exist"'), isTrue);
    });

    test('a double-quoted name accepts with the flag', () {
      const on = SqlParserFlags(doubleQuotedIdentifiers: true);
      expect(aliasOfWith(on, 'SELECT * FROM t AS "x"'), 'x');
      expect(aliasOfWith(on, 'SELECT * FROM t "x"'), 'x');
      expect(parsesWith(on, 'USE SCHEMA "not_exist"'), isTrue);
    });
  });
}

SqlRelation relationOf(String source) {
  final select = selectOf(parseOk(source));
  return select.from!.relations.single;
}
