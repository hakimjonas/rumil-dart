import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlNumber numberItem(String source) {
  final item = selectOf(parseOk(source)).items.single as SqlExpressionItem;
  return item.expression as SqlNumber;
}

void main() {
  group('lowercase floating suffixes', () {
    test('d and f stay in the number token', () {
      for (final raw in ['2.1d', '1.0d', '1.23d', '0.1234567d', '1d', '1f']) {
        expect(numberItem('SELECT $raw').raw, raw, reason: raw);
      }
    });

    test('the uppercase forms keep their raw text', () {
      for (final raw in ['2.1D', '1.5F', '1BD', '1L', '1S', '1Y']) {
        expect(numberItem('SELECT $raw').raw, raw, reason: raw);
      }
    });

    test('a lowercase suffix in a function argument', () {
      final selected = selectOf(
        parseOk('SELECT ifnull(1, 2.1d), nullif(1, 1.0d)'),
      );
      final first = selected.items.first as SqlExpressionItem;
      final call = first.expression as SqlFunctionCall;
      expect((call.arguments.last as SqlNumber).raw, '2.1d');
    });

    test('a lowercase suffix in a named argument', () {
      final selected = selectOf(
        parseOk(
          'SELECT count_min_sketch(t2d, seed => 1, epsilon => 0.5d, '
          'confidence => 0.5d) FROM t2',
        ),
      );
      final call =
          (selected.items.single as SqlExpressionItem).expression
              as SqlFunctionCall;
      final named = call.arguments.whereType<SqlNamedArgument>().toList();
      final epsilon = named.firstWhere(
        (argument) => argument.name == 'epsilon',
      );
      expect((epsilon.value as SqlNumber).raw, '0.5d');
    });
  });

  group('the integer suffixes without a floating form', () {
    test('lowercase l, s, y, and bd stay names', () {
      for (final raw in ['1l', '1s', '1y', '1bd']) {
        final item =
            selectOf(parseOk('SELECT $raw')).items.single as SqlExpressionItem;
        expect(item.expression, isA<SqlColumn>(), reason: raw);
      }
    });
  });

  group('validation', () {
    test('the float range still rejects a lowercase suffix', () {
      expectRejected('select -3.4028235E39f');
      expect(parseOk('select 1.5f'), isNotNull);
    });

    test('the integer range is unchanged', () {
      expectRejected('SELECT 128Y');
      expect(parseOk('SELECT 127Y'), isNotNull);
    });
  });

  group('the six statements', () {
    const statements = <String>[
      'SELECT ifnull(1, 2.1d), ifnull(null, 2.1d)',
      'SELECT nullif(1, 2.1d), nullif(1, 1.0d)',
      'SELECT nvl(1, 2.1d), nvl(null, 2.1d)',
      "SELECT nvl2(null, 1, 2.1d), nvl2('n', 1, 2.1d)",
      'select TIMESTAMP_SECONDS(1.23), TIMESTAMP_SECONDS(1.23d), '
          'TIMESTAMP_SECONDS(FLOAT(1.23))',
      'select TIMESTAMP_SECONDS(0.1234567d), '
          'TIMESTAMP_SECONDS(FLOAT(0.1234567))',
    ];
    for (final sql in statements) {
      test(sql, () {
        parseOk(sql);
      });
    }
  });
}
