import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlDescribeNamespace describeNamespaceOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlDescribeNamespace>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  return parsed.metadata! as SqlDescribeNamespace;
}

SqlShowCurrentNamespace showCurrentOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlShowCurrentNamespace>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  return parsed.metadata! as SqlShowCurrentNamespace;
}

SqlShowPartitions showPartitionsOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlShowPartitions>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  return parsed.metadata! as SqlShowPartitions;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('DESCRIBE namespace', () {
    test('SCHEMA with EXTENDED', () {
      final describe = describeNamespaceOf(
        'DESCRIBE SCHEMA EXTENDED test_schema',
      );
      expect(describe.command, SqlDescribeCommand.describe);
      expect(describe.namespaceKind, 'SCHEMA');
      expect(describe.extended, isTrue);
      expect(describe.name.joined, 'test_schema');
    });

    test('the DESC abbreviation without EXTENDED', () {
      final describe = describeNamespaceOf('DESC SCHEMA test_schema');
      expect(describe.command, SqlDescribeCommand.desc);
      expect(describe.extended, isFalse);
      expect(describe.name.joined, 'test_schema');
    });

    test('DATABASE and NAMESPACE', () {
      expect(
        describeNamespaceOf('DESCRIBE DATABASE db').namespaceKind,
        'DATABASE',
      );
      expect(
        describeNamespaceOf('DESCRIBE NAMESPACE ns').namespaceKind,
        'NAMESPACE',
      );
    });

    test('an identifier-lite name', () {
      final describe = describeNamespaceOf(
        "DESCRIBE SCHEMA IDENTIFIER('id' || 'ent')",
      );
      expect(describe.name.joined, "'id' || 'ent'");
      expect(describe.extended, isFalse);
    });

    test('DESCRIBE SCHEMA without a name is a relation', () {
      final parsed = parseOk('DESCRIBE SCHEMA');
      expect(parsed.metadata, isA<SqlDescribe>());
      expect((parsed.metadata! as SqlDescribe).name!.joined, 'SCHEMA');
    });
  });

  group('SHOW current namespace', () {
    test('SCHEMA, DATABASE, and NAMESPACE', () {
      expect(showCurrentOf('SHOW CURRENT SCHEMA').namespaceKind, 'SCHEMA');
      expect(showCurrentOf('SHOW CURRENT DATABASE').namespaceKind, 'DATABASE');
      expect(
        showCurrentOf('SHOW CURRENT NAMESPACE').namespaceKind,
        'NAMESPACE',
      );
    });

    test('rejects a missing namespace word', () {
      expectNotSuccess('SHOW CURRENT');
    });
  });

  group('SHOW PARTITIONS', () {
    test('an identifier-lite name', () {
      final show = showPartitionsOf("SHOW PARTITIONS IDENTIFIER('test_show')");
      expect(show.name.joined, 'test_show');
      expect(show.partition, isNull);
    });

    test('a dotted name and partition spec', () {
      final show = showPartitionsOf('SHOW PARTITIONS db.t PARTITION (ds=1)');
      expect(show.name.parts, ['db', 't']);
      expect(show.partition!.values.single.name.joined, 'ds');
    });

    test('rejects a missing name', () {
      expectNotSuccess('SHOW PARTITIONS');
    });
  });

  group('metadata boundaries', () {
    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('SET x = 5').metadata, isA<SqlSet>());
      expect(parseOk('DECLARE a STRING').metadata, isA<SqlDeclare>());
      expect(parseOk('USE db').metadata, isA<SqlUse>());
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(parseOk('SHOW TABLES').metadata, isA<SqlShow>());
      expect(parseOk('EXPLAIN SELECT 1').metadata, isA<SqlExplain>());
      expect(parseOk('TRUNCATE TABLE t').metadata, isA<SqlTruncate>());
      expect(parseOk('RESET x').metadata, isA<SqlReset>());
      expect(describeNamespaceOf('DESCRIBE SCHEMA s').name.joined, 's');
    });
  });
}
