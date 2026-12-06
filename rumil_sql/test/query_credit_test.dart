import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('query credit', () {
    test('a CTE with RECURSIVE, a set-operation body, and organization', () {
      final parsed = parseOk(
        'WITH RECURSIVE t(x) AS (SELECT 1) SELECT * FROM t '
        'UNION ALL SELECT 2 ORDER BY 1 LIMIT 1 OFFSET 0',
      );
      final query = parsed.ast!;
      expect(query.body, isA<SqlWith>());
      final withBody = query.body as SqlWith;
      expect(withBody.recursive, isTrue);
      expect(withBody.ctes, hasLength(1));
      expect(query.orderBy, hasLength(1));
      expect(query.limit, isA<SqlLimitExpression>());
      expect(query.offset, isA<SqlOffset>());
    });

    test('MAX RECURSION LEVEL is part of the CTE prefix', () {
      final parsed = parseOk(
        'WITH RECURSIVE t(x) MAX RECURSION LEVEL 2 AS (SELECT 1) '
        'SELECT * FROM t',
      );
      expect((parsed.ast!.body as SqlWith).recursive, isTrue);
    });
  });
}
