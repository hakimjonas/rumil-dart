import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

bool accepts(SqlParserFlags flags, String source) =>
    parseSql(source, flags: flags) is Success<ParseError, SqlParsed>;

SqlParsed parsedWith(SqlParserFlags flags, String source) {
  final result = parseSql(source, flags: flags);
  expect(result, isA<Success<ParseError, SqlParsed>>(), reason: source);
  return (result as Success<ParseError, SqlParsed>).value;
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

    test('a double-quoted string is a string by default', () {
      final select = selectOf(parseOk('SELECT "x"'));
      final item = select.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlString>());
      // The identifier positions reject by default.
      expect(
        parseSql('SELECT * FROM t AS "x"') is Success<ParseError, SqlParsed>,
        isFalse,
      );
      expect(
        parseSql('USE SCHEMA "not_exist"') is Success<ParseError, SqlParsed>,
        isFalse,
      );
    });

    test('a double-quoted name is the quoted identifier with the flag', () {
      const on = SqlParserFlags(doubleQuotedIdentifiers: true);
      final select = selectOf(parsedWith(on, 'SELECT "x"'));
      final item = select.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlColumn>());
      expect((item.expression as SqlColumn).name.joined, 'x');

      expect(accepts(on, 'SELECT * FROM t AS "x"'), isTrue);
      expect(accepts(on, 'SELECT * FROM t "x"'), isTrue);
      expect(accepts(on, 'USE SCHEMA "not_exist"'), isTrue);
      expect(accepts(on, 'DATE "x"'), isFalse);
    });

    test('the legacy identifier flag disables the identifier clause', () {
      const legacy = SqlParserFlags(legacyIdentifierClauseOnly: true);
      expect(accepts(legacy, "SELECT * FROM t AS IDENTIFIER('x')"), isFalse);
      expect(accepts(legacy, "SELECT * FROM t IDENTIFIER('x')"), isFalse);
      expect(accepts(legacy, "SELECT * FROM IDENTIFIER('x').t"), isFalse);
      // The expression's IDENTIFIER(...)(args) form keeps its behavior.
      expect(accepts(legacy, "SELECT * FROM IDENTIFIER('x')(a)"), isTrue);
    });

    test('a strict-non-reserved multipart part rejects', () {
      expect(
        parseSql('SELECT * FROM a.join') is Success<ParseError, SqlParsed>,
        isFalse,
      );
      expect(
        parseSql('SELECT * FROM stream a.join')
            is Success<ParseError, SqlParsed>,
        isFalse,
      );
      expect(accepts(const SqlParserFlags(), 'SELECT * FROM a.b'), isTrue);
      expect(accepts(const SqlParserFlags(), 'SELECT * FROM a.`join`'), isTrue);
      expect(
        accepts(const SqlParserFlags(), "SELECT * FROM a.IDENTIFIER('join')"),
        isTrue,
      );
    });
    test('the flags have value equality for the grammar cache', () {
      expect(const SqlParserFlags(), const SqlParserFlags());
      expect(
        const SqlParserFlags(doubleQuotedIdentifiers: true),
        const SqlParserFlags(doubleQuotedIdentifiers: true),
      );
      expect(
        const SqlParserFlags(),
        isNot(const SqlParserFlags(legacyIdentifierClauseOnly: true)),
      );
      expect(const SqlParserFlags().hashCode, const SqlParserFlags().hashCode);
    });
  });
}

SqlRelation relationOf(String source) {
  final select = selectOf(parseOk(source));
  return select.from!.relations.single;
}
