import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlSemiStructuredExtract extractOf(String source) =>
    onlyExpression(source) as SqlSemiStructuredExtract;

void main() {
  group('path forms', () {
    test('a word first part', () {
      final extract = extractOf('SELECT a:price');
      expect(extract.path, r'$.price');
      expect(extract.alias, 'price');
      expect(extract.operand, isA<SqlColumn>());
    });

    test('a backticked first part', () {
      final extract = extractOf('SELECT a:`b.c`');
      expect(extract.path, r'$.`b.c`');
      expect(extract.alias, 'b.c');
    });

    test('a bracketed string first part', () {
      final extract = extractOf("SELECT a:['name']");
      expect(extract.path, r"$['name']");
      expect(extract.alias, 'name');
    });

    test('a bracketed integer first part has no alias', () {
      final extract = extractOf('SELECT a:[0]');
      expect(extract.path, r'$[0]');
      expect(extract.alias, isNull);
    });

    test('dot parts', () {
      final extract = extractOf('SELECT a:b.c.d');
      expect(extract.path, r'$.b.c.d');
      expect(extract.alias, 'd');
    });

    test('a bracketed string part', () {
      final extract = extractOf("SELECT a:metadata['version']");
      expect(extract.path, r"$.metadata['version']");
      expect(extract.alias, 'version');
    });

    test('a bracketed integer part is not named', () {
      final extract = extractOf('SELECT a:metadata.tags[0]');
      expect(extract.path, r'$.metadata.tags[0]');
      expect(extract.alias, 'tags');
    });

    test('a bracketed identifier part', () {
      final extract = extractOf('SELECT a:b[c]');
      expect(extract.path, r'$.b[c]');
      expect(extract.alias, 'c');
    });

    test('chained paths mix word, bracket, and index parts', () {
      final extract = extractOf("SELECT a:b[0].c[1]['d']");
      expect(extract.path, r"$.b[0].c[1]['d']");
      expect(extract.alias, 'd');
    });

    test('a bracketed first part followed by parts', () {
      final extract = extractOf('SELECT a:[0].id');
      expect(extract.path, r'$[0].id');
      expect(extract.alias, 'id');
    });

    test('a quoted field with a dot keeps the dot inside the name', () {
      final extract = extractOf("SELECT a:['field.name']");
      expect(extract.path, r"$['field.name']");
      expect(extract.alias, 'field.name');
    });
  });

  group('bases and precedence', () {
    test('a cast after the path', () {
      final cast = onlyExpression('SELECT a:b::int') as SqlCast;
      expect(cast.operand, isA<SqlSemiStructuredExtract>());
      expect((cast.operand as SqlSemiStructuredExtract).path, r'$.b');
    });

    test('a cast before the path', () {
      final extract = extractOf('SELECT a::int:b');
      expect(extract.operand, isA<SqlCast>());
      expect(extract.path, r'$.b');
    });

    test('a subscript before the path', () {
      final extract = extractOf('SELECT a[0]:b');
      expect(extract.operand, isA<SqlSubscript>());
      expect(extract.path, r'$.b');
    });

    test('a qualified name base', () {
      final extract = extractOf('SELECT a.b:c');
      expect((extract.operand as SqlColumn).name.joined, 'a.b');
    });

    test('a function-call base', () {
      final extract = extractOf('SELECT f(x):b');
      expect(extract.operand, isA<SqlFunctionCall>());
    });

    test('a parenthesised base', () {
      final extract = extractOf('SELECT (a):b');
      expect(extract.operand, isA<SqlColumn>());
    });

    test('whitespace around the colon and parts', () {
      final extract = extractOf('SELECT a : b . c');
      expect(extract.path, r'$.b.c');
      expect(extract.alias, 'c');
    });

    test('brackets and dots after the colon stay in the path', () {
      final extract = extractOf('SELECT a:b[0].c');
      expect(extract.path, r'$.b[0].c');
      expect(extract.alias, 'c');
    });

    test('a path inside a function argument', () {
      final call = onlyExpression('SELECT typeof(a:name)') as SqlFunctionCall;
      expect(call.arguments.single, isA<SqlSemiStructuredExtract>());
    });

    test('a path in a coalesce', () {
      final call =
          onlyExpression("SELECT coalesce(a:missing, 'x')") as SqlFunctionCall;
      expect(call.arguments.first, isA<SqlSemiStructuredExtract>());
    });

    test('a dereference on a parenthesised path', () {
      final dereference = onlyExpression('SELECT (v:b).c') as SqlDereference;
      expect(dereference.base, isA<SqlSemiStructuredExtract>());
      expect(dereference.field, 'c');
    });
  });

  group('rejections', () {
    test('an empty path', () {
      expectRejected('SELECT a:');
    });

    test('a wildcard path', () {
      expectRejected('SELECT a:*');
    });

    test('a bracketed unquoted first part', () {
      expectRejected('SELECT a:[name]');
    });

    test('a dot before the first part', () {
      expectRejected('SELECT a:.[b]');
    });

    test('a non-integer bracket index', () {
      expectRejected('SELECT a:[1.5]');
    });

    test('a missing closing bracket', () {
      expectRejected('SELECT a:[0');
    });

    test('an end of input after a path dot or bracket rejects', () {
      expectRejected('SELECT v:b.');
      expectRejected('SELECT v:b[');
    });

    test('a clause keyword is a path name in the default mode', () {
      expect(extractOf('SELECT v: FROM t').path, r'$.FROM');
      expect(extractOf('SELECT v: WHERE x').path, r'$.WHERE');
      expect(extractOf('SELECT v: SELECT').path, r'$.SELECT');
      expect(extractOf('SELECT v:group').path, r'$.group');
      expect(extractOf('SELECT v:minus').path, r'$.minus');
      expect(extractOf('SELECT v:a.from').path, r'$.a.from');
      expect(extractOf('SELECT v:a.where').path, r'$.a.where');
      expect(extractOf('SELECT v:a[from]').path, r'$.a[from]');
      expect(extractOf('SELECT v:a[select]').path, r'$.a[select]');
    });

    test('a quoted clause keyword is a name', () {
      expect(extractOf('SELECT v:`from`').path, r'$.`from`');
      expect(extractOf("SELECT v:['from']").path, r"$['from']");
    });

    test('a strict non-reserved word is a name', () {
      expect(extractOf('SELECT v:join').path, r'$.join');
      expect(extractOf('SELECT v:a.join').path, r'$.a.join');
    });
  });

  group('lexer', () {
    test('the double colon is still one token', () {
      final cast = onlyExpression('SELECT a::int') as SqlCast;
      expect(cast.type.name, 'int');
    });

    test('a spaced colon is a path', () {
      expect(extractOf('SELECT a : b').path, r'$.b');
    });
  });

  group('round-trip', () {
    test('the path forms', () {
      const source =
          "SELECT a:price, b:['name'], c:[0].id, d:metadata['version'], "
          'e:`field.name`, f:b[0].c[1]';
      final parsed = parseOk(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
    });
  });
}
