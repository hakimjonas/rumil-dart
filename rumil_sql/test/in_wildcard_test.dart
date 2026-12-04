import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('IN wildcard', () {
    test('a star is the sole list item', () {
      final predicate = onlyExpression('SELECT 5 IN (*)') as SqlIn;
      expect(predicate.negated, isFalse);
      expect(predicate.values, hasLength(1));
      expect(predicate.values.single, isA<SqlStar>());
    });

    test('NOT IN (*) keeps the negation', () {
      final predicate = onlyExpression('SELECT 5 NOT IN (*)') as SqlIn;
      expect(predicate.negated, isTrue);
      expect(predicate.values.single, isA<SqlStar>());
    });

    test('a plain list keeps its expressions', () {
      final predicate = onlyExpression('SELECT 5 IN (1, 2)') as SqlIn;
      expect(predicate.values, hasLength(2));
      expect(predicate.values, everyElement(isA<SqlNumber>()));
    });

    test('the subquery form is unchanged', () {
      final predicate =
          onlyExpression('SELECT 5 IN (SELECT 1)') as SqlInSubquery;
      expect(predicate.negated, isFalse);
    });

    test('an empty list rejects', () {
      expectRejected('SELECT 5 IN ()');
    });

    test('a mixed list rejects', () {
      expectRejected('SELECT 5 IN (*, 1)');
    });

    test('the quantified list still rejects a star', () {
      expectRejected('SELECT 5 LIKE ANY (*)');
    });

    test('the statements round-trip', () {
      for (final source in [
        'SELECT 5 IN (*) FROM v1',
        'SELECT 1 FROM v1 WHERE 4 IN (*)',
      ]) {
        parseOk(source);
      }
    });
  });
}
