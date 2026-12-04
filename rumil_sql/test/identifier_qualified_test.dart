import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('identifier-lite qualified names', () {
    test('a literal and a bare part form one table name', () {
      final select = selectOf(parseOk("SELECT * FROM IDENTIFIER('s').tab"));
      final table = select.from!.relations.single as SqlTable;
      expect(table.name.parts, ['s', 'tab']);
    });

    test('two literal parts form one table name', () {
      final select = selectOf(
        parseOk("SELECT * FROM IDENTIFIER('s').IDENTIFIER('tab')"),
      );
      final table = select.from!.relations.single as SqlTable;
      expect(table.name.parts, ['s', 'tab']);
    });

    test('a literal part in a column reference', () {
      final column = onlyExpression("SELECT IDENTIFIER('s').tab") as SqlColumn;
      expect(column.name.parts, ['s', 'tab']);
    });

    test('two literal parts in a column reference', () {
      final column =
          onlyExpression("SELECT IDENTIFIER('s').IDENTIFIER('tab')")
              as SqlColumn;
      expect(column.name.parts, ['s', 'tab']);
    });

    test('a three-part chain mixes all part forms', () {
      final column =
          onlyExpression("SELECT IDENTIFIER('a').b.IDENTIFIER('c')")
              as SqlColumn;
      expect(column.name.parts, ['a', 'b', 'c']);
    });

    test('a single literal part is a column', () {
      final column = onlyExpression("SELECT IDENTIFIER('s')") as SqlColumn;
      expect(column.name.parts, ['s']);
    });

    test('a qualified literal stays a single part where required', () {
      expectRejected("SELECT 1 AS IDENTIFIER('a.b')");
    });

    test('ordinary multipart names keep their parts', () {
      final column = onlyExpression('SELECT s.tab') as SqlColumn;
      expect(column.name.parts, ['s', 'tab']);
      final quoted = onlyExpression('SELECT `s`.`tab`') as SqlColumn;
      expect(quoted.name.parts, ['s', 'tab']);
    });

    test('the two statements round-trip', () {
      for (final source in [
        "SELECT * FROM IDENTIFIER('s').IDENTIFIER('tab')",
        "SELECT * FROM IDENTIFIER('s').tab",
      ]) {
        parseOk(source);
      }
    });
  });
}
