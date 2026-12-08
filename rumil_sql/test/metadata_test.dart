import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlDescribe describeOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlDescribe>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlDescribe;
}

SqlShow showOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlShow>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlShow;
}

/// A rejection whose reported location is the statement start.
///
/// The parse still fails; the metadata alternatives report the first keyword
/// they tried rather than the trailing token, so [expectRejected]'s located
/// requirement does not apply.
void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('DESCRIBE relation', () {
    test('DESCRIBE name', () {
      final describe = describeOf('DESCRIBE t');
      expect(describe.command, SqlDescribeCommand.describe);
      expect(describe.kind, SqlDescribeKind.relation);
      expect(describe.name!.joined, 't');
      expect(describe.table, isFalse);
      expect(describe.extended, isFalse);
    });

    test('DESC abbreviation', () {
      final describe = describeOf('DESC default.t');
      expect(describe.command, SqlDescribeCommand.desc);
      expect(describe.name!.joined, 'default.t');
    });

    test('TABLE keyword', () {
      expect(describeOf('DESCRIBE TABLE t').table, isTrue);
    });

    test('EXTENDED and FORMATTED', () {
      expect(describeOf('DESCRIBE EXTENDED t').extended, isTrue);
      expect(describeOf('DESC FORMATTED t').formatted, isTrue);
      final both = describeOf('DESC TABLE EXTENDED t');
      expect(both.table, isTrue);
      expect(both.extended, isTrue);
    });

    test('a partition spec', () {
      final describe = describeOf(
        "DESC EXTENDED t PARTITION (ds='2017-08-01', hr=10)",
      );
      expect(describe.partition!.values.map((value) => value.name.joined), [
        'ds',
        'hr',
      ]);
      expect(
        (describe.partition!.values.first.value! as SqlString).value,
        '2017-08-01',
      );
      expect((describe.partition!.values.last.value! as SqlNumber).raw, '10');
    });

    test('a column name', () {
      final describe = describeOf('desc formatted char_tbl c');
      expect(describe.column!.joined, 'c');
      expect(describe.formatted, isTrue);
    });

    test('AS JSON with EXTENDED', () {
      final describe = describeOf('DESCRIBE EXTENDED t AS JSON');
      expect(describe.asJson, isTrue);
      expect(describe.extended, isTrue);
      expect(describe.column, isNull);
    });

    test('an identifier-lite name', () {
      expect(
        describeOf("DESCRIBE TABLE IDENTIFIER('test_desc')").name!.joined,
        'test_desc',
      );
    });

    test('rejects AS JSON without EXTENDED', () {
      expectRejected('DESCRIBE t AS JSON');
    });

    test('rejects AS JSON with a column name', () {
      expectRejected('DESC FORMATTED t a AS JSON');
    });

    test('rejects a partition key without a value', () {
      expectRejected("DESC t PARTITION (c='Us', d)");
    });
  });

  group('DESCRIBE query', () {
    test('DESCRIBE query', () {
      final describe = describeOf('DESCRIBE SELECT * FROM t');
      expect(describe.kind, SqlDescribeKind.query);
      expect(describe.query!.body, isA<SqlSelect>());
    });

    test('DESCRIBE QUERY query', () {
      final describe = describeOf('DESCRIBE QUERY SELECT key FROM t');
      expect(describe.kind, SqlDescribeKind.query);
    });

    test('DESC with a CTE', () {
      final describe = describeOf(
        "DESC WITH s AS (SELECT 'hello' as col1) SELECT * FROM s",
      );
      expect(describe.kind, SqlDescribeKind.query);
      expect(describe.query!.body, isA<SqlWith>());
    });

    test('DESC QUERY VALUES', () {
      final describe = describeOf("DESC QUERY VALUES(1.00D, 'hello')");
      expect(describe.kind, SqlDescribeKind.query);
    });
  });

  group('DESCRIBE function', () {
    test('DESCRIBE FUNCTION name', () {
      final describe = describeOf('DESCRIBE FUNCTION boolean');
      expect(describe.kind, SqlDescribeKind.function);
      expect(describe.name!.joined, 'boolean');
      expect(describe.extended, isFalse);
    });

    test('DESC FUNCTION EXTENDED name', () {
      final describe = describeOf('DESC FUNCTION EXTENDED boolean');
      expect(describe.command, SqlDescribeCommand.desc);
      expect(describe.extended, isTrue);
    });

    test('an identifier-lite function name', () {
      final describe = describeOf(
        "DESCRIBE FUNCTION IDENTIFIER('ident.' || 'myDoubleAvg')",
      );
      expect(describe.name!.joined, "'ident.' || 'myDoubleAvg'");
    });

    test('an operator function name', () {
      final describe = describeOf('DESC FUNCTION +');
      expect(describe.name, isNull);
      expect(describe.functionName, '+');
    });
  });

  group('SHOW TABLES and SHOW VIEWS', () {
    test('SHOW TABLES', () {
      final show = showOf('SHOW TABLES');
      expect(show.kind, SqlShowKind.tables);
      expect(show.namespace, isNull);
      expect(show.pattern, isNull);
    });

    test('SHOW TABLES IN and FROM', () {
      expect(showOf('SHOW TABLES IN showdb').namespace!.joined, 'showdb');
      expect(showOf('SHOW TABLES FROM showdb').namespace!.joined, 'showdb');
    });

    test('SHOW TABLES LIKE and bare pattern', () {
      expect(showOf("SHOW TABLES LIKE 'show_t*'").pattern, 'show_t*');
      expect(showOf("SHOW TABLES 'show_t*'").pattern, 'show_t*');
    });

    test('SHOW VIEWS with namespace and pattern', () {
      final show = showOf("SHOW VIEWS IN showdb LIKE 'view_*'");
      expect(show.kind, SqlShowKind.views);
      expect(show.namespace!.joined, 'showdb');
      expect(show.pattern, 'view_*');
      expect(showOf("SHOW VIEWS 'view_*'").pattern, 'view_*');
    });
  });

  group('SHOW COLUMNS', () {
    test('IN with a namespace', () {
      final show = showOf('SHOW COLUMNS IN showcolumn1 FROM showdb');
      expect(show.kind, SqlShowKind.columns);
      expect(show.name!.joined, 'showcolumn1');
      expect(show.namespace!.joined, 'showdb');
    });

    test('FROM with a dotted table', () {
      final show = showOf('SHOW COLUMNS FROM showdb.showcolumn1');
      expect(show.name!.joined, 'showdb.showcolumn1');
      expect(show.namespace, isNull);
    });
  });

  group('SHOW CREATE TABLE', () {
    test('plain and AS SERDE', () {
      final plain = showOf('SHOW CREATE TABLE tbl');
      expect(plain.kind, SqlShowKind.createTable);
      expect(plain.name!.joined, 'tbl');
      expect(plain.asSerde, isFalse);
      expect(showOf('SHOW CREATE TABLE tbl AS SERDE').asSerde, isTrue);
    });
  });

  group('SHOW TABLE EXTENDED', () {
    test('LIKE with a namespace', () {
      final show = showOf("SHOW TABLE EXTENDED IN db LIKE 'show_t*'");
      expect(show.kind, SqlShowKind.tableExtended);
      expect(show.namespace!.joined, 'db');
      expect(show.pattern, 'show_t*');
      expect(show.partition, isNull);
    });

    test('LIKE with a partition spec', () {
      final show = showOf(
        "SHOW TABLE EXTENDED LIKE 'show_t*' PARTITION(c='Us', d=1)",
      );
      expect(show.partition!.values.map((value) => value.name.joined), [
        'c',
        'd',
      ]);
    });

    test('rejects a missing LIKE', () {
      expectRejected('SHOW TABLE EXTENDED');
      expectNotSuccess("SHOW TABLE EXTENDED PARTITION(c='Us', d=1)");
    });
  });

  group('SHOW TBLPROPERTIES', () {
    test('without a key', () {
      final show = showOf('SHOW TBLPROPERTIES tbl');
      expect(show.kind, SqlShowKind.tblProperties);
      expect(show.name!.joined, 'tbl');
      expect(show.key, isNull);
    });

    test('with a string key', () {
      expect(showOf('SHOW TBLPROPERTIES tbl("p1")').key, 'p1');
    });

    test('with an identifier key', () {
      expect(showOf('SHOW TBLPROPERTIES tbl(p1)').key, 'p1');
    });

    test('an identifier-lite table name', () {
      expect(
        showOf("SHOW TBLPROPERTIES IDENTIFIER('ta' || 'b')").name!.joined,
        "'ta' || 'b'",
      );
    });
  });

  group('metadata boundaries', () {
    test('other statement classes keep their AST slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('SELECT 1').metadata, isNull);
      expect(parseOk('CREATE TABLE t (a INT)').metadata, isNull);
      expect(parseOk('INSERT INTO t VALUES (1)').metadata, isNull);
    });

    test(
      'parses the extra SHOW forms and rejects the identifier-lite scope',
      () {
        expect(parseOk('SHOW FUNCTIONS').metadata, isA<SqlExtraStatement>());
        expect(parseOk('SHOW CATALOGS').metadata, isA<SqlExtraStatement>());
        expectNotSuccess("SHOW IDENTIFIER('USER') FUNCTIONS");
      },
    );

    test('rejects a non-query after DESCRIBE', () {
      expectRejected("DESCRIBE INSERT INTO desc_temp1 VALUES (1, 'val1')");
    });
  });
}
