import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlRefresh refreshOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlRefresh>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlRefresh;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('REFRESH TABLE', () {
    test('a plain name', () {
      final refresh = refreshOf('REFRESH TABLE a.b.c');
      expect(refresh.kind, SqlRefreshKind.table);
      expect(refresh.name!.parts, ['a', 'b', 'c']);
      expect(refresh.resource, isNull);
    });

    test('an identifier-lite name', () {
      final refresh = refreshOf("REFRESH TABLE IDENTIFIER('ta' || 'b')");
      expect(refresh.kind, SqlRefreshKind.table);
      expect(refresh.name!.joined, "'ta' || 'b'");
    });

    test('a dotted string-literal name stays one part', () {
      final refresh = refreshOf(
        "REFRESH TABLE IDENTIFIER('identifier_clause_test_schema.test_table')",
      );
      expect(refresh.name!.joined, 'identifier_clause_test_schema.test_table');
    });

    test('lower case', () {
      expect(refreshOf('refresh table t').kind, SqlRefreshKind.table);
    });
  });

  group('REFRESH FUNCTION', () {
    test('a plain name', () {
      final refresh = refreshOf('REFRESH FUNCTION a.b.c');
      expect(refresh.kind, SqlRefreshKind.function);
      expect(refresh.name!.parts, ['a', 'b', 'c']);
      expect(refresh.resource, isNull);
    });

    test('an identifier-lite name', () {
      final refresh = refreshOf(
        "REFRESH FUNCTION IDENTIFIER('ident.' || 'myDoubleAvg')",
      );
      expect(refresh.kind, SqlRefreshKind.function);
      expect(refresh.name!.joined, "'ident.' || 'myDoubleAvg'");
    });
  });

  group('REFRESH resource', () {
    test('a string literal keeps its quotes', () {
      final refresh = refreshOf("REFRESH '/tmp/warehouse'");
      expect(refresh.kind, SqlRefreshKind.resource);
      expect(refresh.resource, "'/tmp/warehouse'");
      expect(refresh.name, isNull);
    });

    test('a bare resource word', () {
      expect(refreshOf('REFRESH my_resource').resource, 'my_resource');
    });

    test('bare REFRESH is an empty resource', () {
      // The pinned `REFRESH (stringLit | .*?)` accepts a zero-width remainder.
      final refresh = refreshOf('REFRESH');
      expect(refresh.kind, SqlRefreshKind.resource);
      expect(refresh.resource, '');
    });

    test('a word after TABLE/FUNCTION with no name is a resource', () {
      // `REFRESH TABLE identifierReference` needs a name; the pinned catch-all
      // then reads the whole remainder as one resource.
      expect(refreshOf('REFRESH TABLE').resource, 'TABLE');
      expect(refreshOf('REFRESH FUNCTION').resource, 'FUNCTION');
    });
  });

  group('REFRESH boundaries', () {
    test('rejects trailing input and a misspelled keyword', () {
      expectNotSuccess('REFRESH TABLE t x');
      expectNotSuccess('REFRES TABLE t');
    });

    test('an EXPLAIN wraps a REFRESH', () {
      final parsed = parseOk('EXPLAIN REFRESH TABLE t');
      expect(parsed.metadata, isA<SqlExplain>());
      final explain = parsed.metadata! as SqlExplain;
      expect(explain.statement, isA<SqlRefresh>());
      expect((explain.statement as SqlRefresh).name!.joined, 't');
    });

    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('DELETE FROM t').dml, isNotNull);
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
