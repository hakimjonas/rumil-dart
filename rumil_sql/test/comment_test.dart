import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlComment commentOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlComment>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlComment;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('COMMENT ON', () {
    test('TABLE with an identifier-lite name', () {
      final comment = commentOf(
        "COMMENT ON TABLE IDENTIFIER('test_comment') IS 'table comment'",
      );
      expect(comment.kind, SqlCommentKind.table);
      expect(comment.name.joined, 'test_comment');
      expect(comment.comment, 'table comment');
    });

    test('TABLE with a dotted string-literal name', () {
      final comment = commentOf(
        "COMMENT ON TABLE IDENTIFIER('a.b.c.d') IS 'hello'",
      );
      expect(comment.name.joined, 'a.b.c.d');
      expect(comment.comment, 'hello');
    });

    test('SCHEMA with an identifier-lite name', () {
      final comment = commentOf(
        "COMMENT ON SCHEMA IDENTIFIER('id' || 'ent') IS 'some comment'",
      );
      expect(comment.kind, SqlCommentKind.schema);
      expect(comment.name.joined, "'id' || 'ent'");
      expect(comment.comment, 'some comment');
    });

    test('DATABASE and NAMESPACE', () {
      final database = commentOf("COMMENT ON DATABASE db IS 'db comment'");
      expect(database.kind, SqlCommentKind.database);
      expect(database.comment, 'db comment');
      final namespace = commentOf('COMMENT ON NAMESPACE ns IS NULL');
      expect(namespace.kind, SqlCommentKind.namespace);
      expect(namespace.comment, isNull);
    });

    test('IS NULL removes the comment', () {
      final comment = commentOf('COMMENT ON TABLE t IS NULL');
      expect(comment.comment, isNull);
      expect(comment.name.joined, 't');
    });

    test('rejects the VIEW and COLUMN forms', () {
      expectNotSuccess("COMMENT ON VIEW v IS 'x'");
      expectNotSuccess("COMMENT ON COLUMN t.c IS 'x'");
    });

    test('rejects missing IS, missing comment, and missing ON', () {
      expectNotSuccess("COMMENT ON TABLE t 'x'");
      expectNotSuccess('COMMENT ON TABLE t IS');
      expectNotSuccess("COMMENT t IS 'x'");
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DECLARE a STRING').metadata, isA<SqlDeclare>());
      expect(parseOk('USE db').metadata, isA<SqlUse>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(parseOk('EXPLAIN SELECT 1').metadata, isA<SqlExplain>());
      expect(parseOk('TRUNCATE TABLE t').metadata, isA<SqlTruncate>());
      expect(parseOk('RESET x').metadata, isA<SqlReset>());
      expect(
        parseOk('ANALYZE TABLE t COMPUTE STATISTICS').metadata,
        isA<SqlAnalyze>(),
      );
      expect(commentOf("COMMENT ON TABLE t IS 'x'").comment, 'x');
    });
  });
}
