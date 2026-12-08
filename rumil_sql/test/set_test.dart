import 'package:rumil/rumil.dart' show ParseError, Success;
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlSet setOf(String source) {
  final parsed = parseOk(source);
  expect(parsed.metadata, isA<SqlSet>(), reason: source);
  expect(parsed.ast, isNull, reason: source);
  expect(parsed.ddl, isNull, reason: source);
  expect(parsed.dml, isNull, reason: source);
  return parsed.metadata! as SqlSet;
}

void expectNotSuccess(String source) {
  expect(
    parseSql(source),
    isNot(isA<Success<ParseError, SqlParsed>>()),
    reason: source,
  );
}

void main() {
  group('SET configuration', () {
    test('bare SET and SET -v', () {
      final all = setOf('SET');
      expect(all.kind, SqlSetKind.config);
      expect(all.all, isTrue);
      final verbose = setOf('SET -v');
      expect(verbose.verbose, isTrue);
    });

    test('key = value', () {
      final set = setOf('SET spark.sql.ansi.enabled = true');
      expect(set.key, 'spark.sql.ansi.enabled');
      expect(set.value, 'true');
    });

    test('key without a value', () {
      final set = setOf('SET spark.sql.legacy.viewSchemaBindingMode');
      expect(set.key, 'spark.sql.legacy.viewSchemaBindingMode');
      expect(set.value, isNull);
    });

    test('a colon key and a raw value', () {
      expect(setOf("SET hivevar:colname = 'c'").key, 'hivevar:colname');
      expect(
        setOf('SET spark.sql.defaultPath = this is not a path').value,
        'this is not a path',
      );
      expect(
        setOf(
          'SET spark.sql.optimizer.excludedRules='
          'org.apache.spark.sql.catalyst.optimizer.Optimizer\$OptimizeSubqueries',
        ).value,
        'org.apache.spark.sql.catalyst.optimizer.'
        'Optimizer\$OptimizeSubqueries',
      );
    });

    test('a dotted session variable key is a configuration', () {
      expect(setOf('SET session.var1 = 5').key, 'session.var1');
      expect(setOf('SET system.session.var1 = 5').key, 'system.session.var1');
    });

    test('rejects SET -d and an empty SET VARIABLE target', () {
      expectNotSuccess('SET -d');
      expectNotSuccess('SET VARIABLE () = (SELECT 1)');
    });
  });

  group('SET PATH', () {
    test('a schema list', () {
      final set = setOf('SET PATH = spark_catalog.default, system.builtin');
      expect(set.kind, SqlSetKind.path);
      expect(set.path.map((element) => element.schema?.joined), [
        'spark_catalog.default',
        'system.builtin',
      ]);
    });

    test('shortcuts and a backticked part', () {
      final set = setOf('SET PATH = DEFAULT_PATH, SYSTEM_PATH, PATH');
      expect(set.path.map((element) => element.special), [
        'DEFAULT_PATH',
        'SYSTEM_PATH',
        'PATH',
      ]);
      final backtick = setOf('SET PATH = spark_catalog.`sch.b`');
      expect(backtick.path.single.schema!.parts, ['spark_catalog', 'sch.b']);
    });

    test('rejects a one-part schema', () {
      expectNotSuccess('SET PATH = my_schema_no_catalog');
    });
  });

  group('SET TIME ZONE', () {
    test('a zone string and LOCAL', () {
      expect(
        setOf("SET TIME ZONE 'Asia/Hong_Kong'").timeZone,
        'Asia/Hong_Kong',
      );
      expect(setOf('SET TIME ZONE LOCAL').timeZone, 'LOCAL');
    });

    test('an interval', () {
      final hours = setOf('SET TIME ZONE INTERVAL 10 HOURS');
      expect(hours.timeZoneIsInterval, isTrue);
      expect(hours.timeZone, 'INTERVAL 10 HOURS');
      expect(
        setOf("SET TIME ZONE INTERVAL '15:40:32' HOUR TO SECOND").timeZone,
        "INTERVAL '15:40:32' HOUR TO SECOND",
      );
    });

    test('pins the five rejected interval forms', () {
      expectNotSuccess('SET TIME ZONE');
      expectNotSuccess('SET TIME ZONE INTERVAL 3 DAYS');
      expectNotSuccess('SET TIME ZONE INTERVAL 24 HOURS');
      expectNotSuccess("SET TIME ZONE INTERVAL '19:40:32' HOUR TO SECOND");
      expectNotSuccess("SET TIME ZONE INTERVAL 10 HOURS 'GMT+1'");
      expectNotSuccess('SET TIME ZONE INTERVAL 10 HOURS 1 MILLISECOND');
    });
  });

  group('SET VARIABLE', () {
    test('one and several assignments', () {
      final one = setOf('SET VARIABLE var1 = 6');
      expect(one.kind, SqlSetKind.variable);
      expect(one.assignments.single.name.joined, 'var1');
      expect(one.assignments.single.value, isA<SqlNumber>());
      final many = setOf("SET VARIABLE var1 = 6, var2 = 'world', var3 = pi()");
      expect(many.assignments.map((a) => a.name.joined), [
        'var1',
        'var2',
        'var3',
      ]);
      expect(many.assignments[1].value, isA<SqlString>());
      expect(many.assignments[2].value, isA<SqlFunctionCall>());
    });

    test('SET VAR and an identifier-lite target', () {
      expect(setOf('SET VAR var1 = 8').assignments.single.name.joined, 'var1');
      expect(
        setOf(
          "SET VAR IDENTIFIER('my_var') = 'new_value'",
        ).assignments.single.name.joined,
        'my_var',
      );
    });

    test('DEFAULT and a scalar subquery value', () {
      expect(
        setOf('SET VARIABLE var1 = DEFAULT').assignments.single.value,
        isA<SqlColumn>(),
      );
      expect(
        setOf(
          'SET VARIABLE var1 = (SELECT c1 FROM VALUES(1) AS T(c1))',
        ).assignments.single.value,
        isA<SqlScalarSubquery>(),
      );
      expect(
        setOf("SET VARIABLE var1 = INTERVAL'5' HOUR").assignments.single.value,
        isA<SqlIntervalMulti>(),
      );
    });

    test('a row assignment', () {
      final set = setOf(
        'SET VARIABLE (var1, var2) = '
        '(SELECT c1, c2 FROM VALUES(10, 11) AS T(c1, c2))',
      );
      expect(set.targets.map((name) => name.joined), ['var1', 'var2']);
      expect(set.query, isNotNull);
      expect(set.query!.body, isA<SqlSelect>());
    });

    test('a row assignment with a CTE', () {
      final set = setOf(
        'SET VARIABLE (var1) = (WITH v1(c1) AS (VALUES(1) AS T(c1)) '
        'SELECT DEFAULT + 1 FROM VALUES(1),(2),(3) AS T(c1))',
      );
      expect(set.targets.single.joined, 'var1');
      expect(set.query!.body, isA<SqlWith>());
    });
  });

  group('SET boundaries', () {
    test('other statement classes keep their slot', () {
      expect(parseOk('SELECT 1').ast, isNotNull);
      expect(parseOk('CREATE TABLE t (a INT)').ddl, isNotNull);
      expect(parseOk('INSERT INTO t VALUES (1)').dml, isNotNull);
      expect(parseOk('DESCRIBE t').metadata, isA<SqlDescribe>());
      expect(setOf('SET x = 5').kind, SqlSetKind.config);
    });
  });
}
