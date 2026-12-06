import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExplain explainOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlExplain>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlExplain;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('EXPLAIN', () {
    test('the bare form over a query', () {
      final explain = explainOf('EXPLAIN SELECT * FROM t');
      expect(explain.mode, SqlExplainMode.simple);
      expect(explain.statement, isA<SqlQuery>());
    });

    test('each mode', () {
      expect(
        explainOf('EXPLAIN LOGICAL SELECT 1').mode,
        SqlExplainMode.logical,
      );
      expect(
        explainOf('EXPLAIN FORMATTED SELECT 1').mode,
        SqlExplainMode.formatted,
      );
      expect(
        explainOf('EXPLAIN EXTENDED SELECT 1').mode,
        SqlExplainMode.extended,
      );
      expect(
        explainOf('EXPLAIN CODEGEN SELECT 1').mode,
        SqlExplainMode.codegen,
      );
      expect(explainOf('EXPLAIN COST SELECT 1').mode, SqlExplainMode.cost);
    });

    test('a formatted query with a CTE', () {
      final explain = explainOf(
        'EXPLAIN FORMATTED WITH c AS (SELECT 1) SELECT * FROM c',
      );
      final query = explain.statement as SqlQuery;
      expect(query.body, isA<SqlWith>());
    });

    test('a DDL inner statement', () {
      final explain = explainOf('EXPLAIN FORMATTED CREATE VIEW v AS SELECT 1');
      expect(explain.mode, SqlExplainMode.formatted);
      expect(explain.statement, isA<SqlCreateView>());
    });

    test('a DML inner statement', () {
      final explain = explainOf(
        'EXPLAIN EXTENDED INSERT INTO TABLE t SELECT * FROM s',
      );
      expect(explain.mode, SqlExplainMode.extended);
      expect(explain.statement, isA<SqlInsert>());
    });

    test('a SET inner statement', () {
      final explain = explainOf('EXPLAIN SET x = 5');
      expect(explain.statement, isA<SqlSet>());
      expect((explain.statement as SqlSet).key, 'x');
    });

    test('a DESCRIBE inner statement', () {
      final simple = explainOf('EXPLAIN DESC t');
      expect(simple.statement, isA<SqlDescribe>());
      expect((simple.statement as SqlDescribe).name!.joined, 't');
      final extended = explainOf('EXPLAIN EXTENDED DESC t');
      expect(extended.mode, SqlExplainMode.extended);
      expect((extended.statement as SqlDescribe).extended, isFalse);
      final innerExtended = explainOf('EXPLAIN DESC EXTENDED t');
      expect(innerExtended.mode, SqlExplainMode.simple);
      expect((innerExtended.statement as SqlDescribe).extended, isTrue);
    });

    test('a describe query and a partition describe', () {
      final query = explainOf('EXPLAIN DESC QUERY SELECT * FROM t');
      expect((query.statement as SqlDescribe).kind, SqlDescribeKind.query);
      final partition = explainOf("EXPLAIN DESCRIBE t PARTITION (c='Us', d=2)");
      expect(
        (partition.statement as SqlDescribe).partition!.values,
        hasLength(2),
      );
    });

    test('a nested EXPLAIN', () {
      final explain = explainOf('EXPLAIN EXPLAIN SELECT 1');
      expect(explain.statement, isA<SqlExplain>());
      expect((explain.statement as SqlExplain).statement, isA<SqlQuery>());
    });

    test('rejects a missing inner statement', () {
      expectNotSuccess('EXPLAIN');
      expectNotSuccess('EXPLAIN FORMATTED');
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DECLARE a STRING').metadata, isA<SqlDeclare>());
      expect(parseOk('USE db').metadata, isA<SqlUse>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(explainOf('EXPLAIN SELECT 1').statement, isA<SqlQuery>());
    });
  });
}
