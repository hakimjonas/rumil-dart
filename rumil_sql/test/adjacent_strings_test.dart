import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlString stringItem(String source) {
  final item = selectOf(parseOk(source)).items.single as SqlExpressionItem;
  return item.expression as SqlString;
}

void main() {
  group('adjacent string literals', () {
    test('a single literal keeps its raw text and value', () {
      final string = stringItem("select 'hello'");
      expect(string.raw, "'hello'");
      expect(string.value, 'hello');
    });

    test('single-quoted literals join', () {
      final string = stringItem("select 'hello' 'world'");
      expect(string.raw, "'hello''world'");
      expect(string.value, 'helloworld');
    });

    test('double-quoted and mixed literals join', () {
      expect(stringItem('select "S" "par" "k"').value, 'Spark');
      expect(stringItem('select "S" \'par\' "k"').value, 'Spark');
      expect(stringItem('select \'S\' "par" \'k\'').value, 'Spark');
      expect(stringItem('select "S"\'par\'"k"').value, 'Spark');
    });

    test('a comment between literals is skipped', () {
      expect(
        stringItem("select 'first line' /* comment */ ' - next line'").value,
        'first line - next line',
      );
      expect(
        stringItem("select 'first line' -- line comment\n' - next line'").value,
        'first line - next line',
      );
    });

    test('a comma or an operator stops the concatenation', () {
      final selected = selectOf(parseOk("select 'a', 'b'"));
      expect(selected.items, hasLength(2));
      final sum =
          selectOf(parseOk("select 'a' + 'b'")).items.single
              as SqlExpressionItem;
      expect(sum.expression, isA<SqlBinary>());
    });

    test('an alias follows the joined literal', () {
      final item =
          selectOf(parseOk("select 'S' 'par' 'k' AS c1")).items.single
              as SqlExpressionItem;
      expect((item.expression as SqlString).value, 'Spark');
      expect(item.alias, 'c1');
    });

    test('the literals join inside a function argument', () {
      final item =
          selectOf(parseOk("select upper('he' 'llo')")).items.single
              as SqlExpressionItem;
      final call = item.expression as SqlFunctionCall;
      expect((call.arguments.single as SqlString).value, 'hello');
    });
  });

  group('the five statements', () {
    const statements = <String>[
      "select 'hello' 'world', 'hello' \" \" 'lee'",
      'SELECT "S" "par" "k" AS c1, \'S\' \'par\' \'k\' AS c2, '
          '"S" \'par\' "k" AS c3, \'S\' "par" \'k\' AS c4, '
          '"S"\'par\'"k" AS c5, \'S\'"par"\'k\' AS c6',
      'SELECT "S" "par" "k" AS c1, \'S\' \'par\' \'k\' AS c2, '
          '"S" \'par\' "k" AS c3, \'S\' "par" \'k\' AS c4, '
          '"S"\'par\'"k" AS c5, \'S\'"par"\'k\' AS c6',
      "SELECT 'first line'\n' - next line'\n\t' - third line'\n"
          '\tAS `Three lines to one`',
      "SELECT 'first line'\n' - next line' /* comment */\n"
          "' - third line'\n\tAS `Illegal comment within continuation`",
    ];
    for (final sql in statements) {
      test(sql, () {
        parseOk(sql);
      });
    }
  });
}
