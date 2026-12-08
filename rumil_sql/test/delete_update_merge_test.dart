import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlDelete deleteOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.dml, isA<SqlDelete>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.metadata, isNull, reason: source);
  return parsed.dml! as SqlDelete;
}

SqlUpdate updateOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.dml, isA<SqlUpdate>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.metadata, isNull, reason: source);
  return parsed.dml! as SqlUpdate;
}

SqlMerge mergeOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.dml, isA<SqlMerge>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.metadata, isNull, reason: source);
  return parsed.dml! as SqlMerge;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('DELETE', () {
    test('a bare target', () {
      final delete = deleteOf('DELETE FROM t');
      expect(delete.target.joined, 't');
      expect(delete.alias, isNull);
      expect(delete.where, isNull);
    });

    test('a WHERE condition', () {
      final delete = deleteOf('DELETE FROM db.t WHERE a = 1');
      expect(delete.target.parts, ['db', 't']);
      expect(delete.where, isA<SqlBinary>());
    });

    test('an identifier-lite target', () {
      final delete = deleteOf("DELETE FROM IDENTIFIER('ta' || 'b') WHERE 1=0");
      expect(delete.target.joined, "'ta' || 'b'");
      expect(delete.where, isA<SqlBinary>());
    });

    test('an explicit and an implicit alias', () {
      expect(deleteOf('DELETE FROM t AS x WHERE x.a = 1').alias!.name, 'x');
      expect(deleteOf('DELETE FROM t x WHERE x.a = 1').alias!.name, 'x');
    });

    test('rejects a missing FROM and a missing target', () {
      expectNotSuccess('DELETE t');
      expectNotSuccess('DELETE FROM');
    });
  });

  group('UPDATE', () {
    test('a single assignment', () {
      final update = updateOf('UPDATE t SET c1 = 2');
      expect(update.target.joined, 't');
      expect(update.assignments, hasLength(1));
      expect(update.assignments.single.name.joined, 'c1');
      expect(update.assignments.single.expression, isA<SqlNumber>());
      expect(update.where, isNull);
    });

    test('several assignments and a WHERE condition', () {
      final update = updateOf('UPDATE t SET a = 1, b = c + 1 WHERE c > 0');
      expect(update.assignments.map((a) => a.name.joined), ['a', 'b']);
      expect(update.assignments.last.expression, isA<SqlBinary>());
      expect(update.where, isA<SqlBinary>());
    });

    test('an identifier-lite target', () {
      final update = updateOf("UPDATE IDENTIFIER('ta' || 'b') SET c1 = 2");
      expect(update.target.joined, "'ta' || 'b'");
      expect((update.assignments.single.expression as SqlNumber).raw, '2');
    });

    test('an explicit and an implicit alias', () {
      expect(updateOf('UPDATE t AS x SET a = 1').alias!.name, 'x');
      expect(updateOf('UPDATE t x SET a = 1').alias!.name, 'x');
    });

    test('rejects a missing SET or a missing assignment', () {
      expectNotSuccess('UPDATE t');
      expectNotSuccess('UPDATE t SET a =');
      expectNotSuccess('UPDATE t SET = 1');
    });
  });

  group('MERGE', () {
    test('the identifier-lite target, source, and aliases', () {
      final merge = mergeOf(
        "MERGE INTO IDENTIFIER('ta' || 'b') AS t "
        "USING IDENTIFIER('ta' || 'b') AS s ON s.c1 = t.c1 "
        'WHEN MATCHED THEN UPDATE SET c1 = 3',
      );
      expect(merge.target.joined, "'ta' || 'b'");
      expect(merge.targetAlias!.name, 't');
      expect((merge.source as SqlMergeTableSource).name.joined, "'ta' || 'b'");
      expect(merge.sourceAlias!.name, 's');
      expect(merge.condition, isA<SqlBinary>());
      final action = merge.actions.single as SqlMergeUpdateSet;
      expect(action.condition, isNull);
      expect(action.assignments.single.name.joined, 'c1');
      expect((action.assignments.single.expression as SqlNumber).raw, '3');
    });

    test('a query source', () {
      final merge = mergeOf(
        'MERGE INTO t USING (SELECT * FROM s) AS s ON t.a = s.a '
        'WHEN MATCHED THEN DELETE',
      );
      expect(merge.source, isA<SqlMergeQuerySource>());
      expect(merge.actions.single, isA<SqlMergeDelete>());
    });

    test('WHEN MATCHED conditions, UPDATE SET *, and DELETE', () {
      final merge = mergeOf(
        'MERGE INTO t USING s ON t.a = s.a '
        'WHEN MATCHED AND t.b > 0 THEN UPDATE SET * '
        'WHEN MATCHED THEN DELETE',
      );
      expect(merge.actions, hasLength(2));
      final update = merge.actions.first as SqlMergeUpdateStar;
      expect(update.condition, isA<SqlBinary>());
      expect(merge.actions.last, isA<SqlMergeDelete>());
    });

    test('WHEN NOT MATCHED INSERT * and INSERT VALUES', () {
      final star = mergeOf(
        'MERGE INTO t USING s ON t.a = s.a '
        'WHEN NOT MATCHED THEN INSERT *',
      );
      expect(star.actions.single, isA<SqlMergeInsertStar>());

      final values = mergeOf(
        'MERGE INTO t USING s ON t.a = s.a '
        'WHEN NOT MATCHED AND s.b = 1 THEN INSERT (a, b) VALUES (s.a, s.b)',
      );
      final action = values.actions.single as SqlMergeInsertValues;
      expect(action.condition, isA<SqlBinary>());
      expect(action.columns.map((c) => c.joined), ['a', 'b']);
      expect(action.values, hasLength(2));
    });

    test('clauses keep source order', () {
      final merge = mergeOf(
        'MERGE INTO t USING s ON t.a = s.a '
        'WHEN MATCHED THEN UPDATE SET a = 1 '
        'WHEN MATCHED AND t.b = 2 THEN DELETE '
        'WHEN NOT MATCHED THEN INSERT *',
      );
      expect(merge.actions.map((a) => a.runtimeType).toList(), [
        SqlMergeUpdateSet,
        SqlMergeDelete,
        SqlMergeInsertStar,
      ]);
    });

    test('rejects an out-of-order WHEN NOT MATCHED and a missing action', () {
      expectNotSuccess(
        'MERGE INTO t USING s ON t.a = s.a WHEN NOT MATCHED THEN DELETE',
      );
      expectNotSuccess('MERGE INTO t USING s ON t.a = s.a WHEN MATCHED THEN');
    });
  });

  group('DML boundaries', () {
    test('INSERT keeps its AST', () {
      final insert = parseOk('INSERT INTO t VALUES (1)').dml!;
      expect(insert, isA<SqlInsert>());
      expect((insert as SqlInsert).query.body, isA<SqlInlineTableQuery>());
    });

    test('EXPLAIN wraps the new statements', () {
      for (final source in [
        'DELETE FROM t WHERE a = 1',
        'UPDATE t SET a = 1',
        'MERGE INTO t USING s ON t.a = s.a WHEN MATCHED THEN DELETE',
      ]) {
        final explain = parseOk('EXPLAIN $source').metadata! as SqlExplain;
        expect(explain.mode, SqlExplainMode.simple);
        expect(explain.statement, isA<SqlDml>());
      }
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DECLARE a STRING').metadata, isA<SqlDeclare>());
      expect(parseOk('USE db').metadata, isA<SqlUse>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(parseOk('TRUNCATE TABLE t').metadata, isA<SqlTruncate>());
      expect(parseOk('RESET x').metadata, isA<SqlReset>());
      expect(
        parseOk('ANALYZE TABLE t COMPUTE STATISTICS').metadata,
        isA<SqlAnalyze>(),
      );
      expect(parseOk("COMMENT ON TABLE t IS 'x'").metadata, isA<SqlComment>());
    });
  });
}
