import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlRelation onlyRelation(String source) =>
    selectOf(parseOk(source)).from!.relations.single;

void main() {
  group('parenthesized joins', () {
    test('an aliased subquery as the first join input', () {
      final relation = onlyRelation(
        'SELECT * FROM ((SELECT 1 AS x) ss1 '
        'JOIN t2 ON x = y) j',
      );
      final aliased = relation as SqlAliasedRelation;
      expect(aliased.alias.name, 'j');
      final join = aliased.relation as SqlJoin;
      final left = join.left as SqlSubquery;
      expect(left.alias?.name, 'ss1');
      expect(join.right, isA<SqlTable>());
    });

    test('a parenthesized aliased subquery keeps its nested alias', () {
      final relation = onlyRelation('SELECT * FROM ((SELECT 1 AS x) ss1) j');
      final aliased = relation as SqlAliasedRelation;
      expect(aliased.alias.name, 'j');
      final subquery = aliased.relation as SqlSubquery;
      expect(subquery.alias?.name, 'ss1');
    });

    test('a bare subquery relation is unchanged', () {
      final relation = onlyRelation('SELECT * FROM (SELECT 1 AS x) ss1');
      final subquery = relation as SqlSubquery;
      expect(subquery.alias?.name, 'ss1');
    });

    test('a missing close paren still rejects', () {
      expectRejected('SELECT * FROM ((SELECT 1 AS x) ss1 JOIN t2 ON x = y');
    });
  });

  group('lateral subqueries', () {
    test('a lateral subquery keeps its column aliases', () {
      final select = selectOf(
        parseOk('SELECT * FROM t, LATERAL (SELECT x) ss2(y)'),
      );
      final lateral = select.from!.relations.last as SqlLateralRelation;
      final subquery = lateral.relation as SqlSubquery;
      expect(subquery.alias?.name, 'ss2');
      expect(subquery.alias?.columns, ['y']);
    });
  });

  group('the two statements', () {
    const statements = <String>[
      'select * from ((select f1/2 as x from int4_tbl) ss1 '
          'join int4_tbl i4 on x = f1) j,\n'
          '   lateral (select x) ss2(y)',
      'select * from ((select f1/2 as x from int4_tbl) ss1 '
          'join int4_tbl i4 on x = f1) j,\n'
          '  lateral (select x) ss2(y)',
    ];
    for (final sql in statements) {
      test(sql, () {
        parseOk(sql);
      });
    }
  });
}
