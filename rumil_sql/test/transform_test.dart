import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlTransform transformOf(String source) =>
    parseOk(source).ast!.body as SqlTransform;

void main() {
  group('transform kinds', () {
    test('SELECT TRANSFORM carries the clause and the FROM relation', () {
      final transform = transformOf(
        "SELECT TRANSFORM(a, b) USING 'cat' AS (a, b) FROM t",
      );
      expect(transform.kind, SqlTransformKind.transform);
      expect(transform.expressions, hasLength(2));
      expect(transform.script, 'cat');
      expect(transform.from, isNotNull);
      final output = transform.output! as SqlTransformIdentifiers;
      expect(output.names, ['a', 'b']);
      expect(output.parenthesized, isTrue);
    });

    test('MAP uses the unparenthesised expression list', () {
      final transform = transformOf("MAP a, b USING 'cat' AS (a, b) FROM t");
      expect(transform.kind, SqlTransformKind.map);
      expect(transform.expressions, hasLength(2));
    });

    test('REDUCE uses the unparenthesised expression list', () {
      final transform = transformOf("REDUCE a, b USING 'cat' AS (a, b) FROM t");
      expect(transform.kind, SqlTransformKind.reduce);
      expect(transform.expressions, hasLength(2));
    });

    test('scalar, case, and window expressions are input expressions', () {
      final transform = transformOf(
        'SELECT TRANSFORM(b, a, CASE WHEN c > 1 THEN 1 ELSE 0 END) '
        "USING 'cat' AS (a, b, c) FROM t WHERE a <= 4",
      );
      expect(transform.expressions, hasLength(3));
      expect(transform.where, isNotNull);
      final windowed = transformOf(
        'SELECT TRANSFORM(b, MAX(a) OVER w) USING \'cat\' AS (a, b) '
        'FROM t WINDOW w AS (PARTITION BY b ORDER BY a)',
      );
      expect(windowed.windows, hasLength(1));
    });

    test('the body keeps GROUP BY, HAVING, and the query organization', () {
      final parsed = parseOk(
        'SELECT TRANSFORM(b, MAX(a)) USING \'cat\' AS (a, b) '
        'FROM t WHERE a <= 4 GROUP BY b HAVING MAX(a) > 0 LIMIT 1',
      );
      final transform = parsed.ast!.body as SqlTransform;
      expect(transform.groupBy, hasLength(1));
      expect(transform.having, isNotNull);
      expect(parsed.ast!.limit, isA<SqlLimitExpression>());
    });

    test('a transform is a set-operation operand', () {
      final query =
          parseOk("SELECT TRANSFORM(a) USING 'cat' FROM t UNION SELECT 1").ast!;
      final operation = query.body as SqlSetOperation;
      expect(operation.left, isA<SqlTransform>());
    });
  });

  group('input expressions', () {
    test('a bare and a qualified star are expressions', () {
      final bare = transformOf("SELECT TRANSFORM(*) USING 'cat' AS (a) FROM t");
      expect(bare.expressions.single, isA<SqlStar>());
      final qualified = transformOf(
        "MAP src.*, src.key USING 'cat' AS (k) FROM src",
      );
      final star = qualified.expressions.first as SqlStar;
      expect(star.qualifier?.joined, 'src');
    });

    test('DISTINCT and ALL are rejected', () {
      expectRejected(
        "SELECT TRANSFORM(DISTINCT b, a) USING 'cat' AS (a, b) FROM t",
      );
      expectRejected("SELECT TRANSFORM(ALL b, a) USING 'cat' AS (a, b) FROM t");
    });

    test('an alias in the input list is rejected', () {
      expectRejected("SELECT TRANSFORM(b AS b_1) USING 'cat' AS (b) FROM t");
      expectRejected("SELECT TRANSFORM(b b_1) USING 'cat' AS (b) FROM t");
    });
  });

  group('output list', () {
    test('typed columns carry the type, NOT NULL, and COMMENT', () {
      final transform = transformOf(
        "SELECT TRANSFORM(a) USING 'cat' "
        "AS (a INT, b STRING NOT NULL COMMENT 'label')",
      );
      final output = transform.output! as SqlTransformColumns;
      expect(output.columns, hasLength(2));
      expect(output.columns[0].name, 'a');
      expect(output.columns[0].type.name, 'INT');
      expect(output.columns[0].notNull, isFalse);
      expect(output.columns[1].notNull, isTrue);
      expect(output.columns[1].comment, 'label');
    });

    test('a backticked name and a nested type are kept', () {
      final transform = transformOf(
        "SELECT TRANSFORM(a) USING 'cat' AS (`a` ARRAY<INT>)",
      );
      final output = transform.output! as SqlTransformColumns;
      expect(output.columns.single.name, 'a');
      expect(output.columns.single.type.elementType?.name, 'INT');
    });

    test('an unparenthesised list is marked', () {
      final transform = transformOf("SELECT TRANSFORM(a) USING 'cat' AS a, b");
      final output = transform.output! as SqlTransformIdentifiers;
      expect(output.parenthesized, isFalse);
      expect(output.names, ['a', 'b']);
    });

    test('the double-parenthesised list parses', () {
      final transform = transformOf(
        "SELECT TRANSFORM(a) USING 'cat' AS ((a INT, b STRING))",
      );
      final output = transform.output! as SqlTransformColumns;
      expect(output.parenthesized, isTrue);
      expect(output.columns, hasLength(2));
    });

    test('the output list is optional', () {
      final transform = transformOf("SELECT TRANSFORM(a) USING 'cat' FROM t");
      expect(transform.output, isNull);
    });
  });

  group('row format', () {
    test('delimited clauses map to their fields', () {
      const source =
          r'SELECT TRANSFORM(a) ROW FORMAT DELIMITED '
          r"FIELDS TERMINATED BY ',' ESCAPED BY '\\' "
          r"COLLECTION ITEMS TERMINATED BY '|' "
          r"MAP KEYS TERMINATED BY ':' "
          r"LINES TERMINATED BY '\n' "
          r"NULL DEFINED AS 'N' "
          r"USING 'cat'";
      final transform = transformOf(source);
      final format = transform.inputRowFormat! as SqlDelimitedRowFormat;
      expect(format.fieldsTerminatedBy, ',');
      expect(format.escapedBy, '\\');
      expect(format.collectionItemsTerminatedBy, '|');
      expect(format.keysTerminatedBy, ':');
      expect(format.linesSeparatedBy, '\n');
      expect(format.nullDefinedAs, 'N');
    });

    test('an empty delimited clause has no values', () {
      final transform = transformOf(
        "SELECT TRANSFORM(a) ROW FORMAT DELIMITED USING 'cat'",
      );
      final format = transform.inputRowFormat! as SqlDelimitedRowFormat;
      expect(format.fieldsTerminatedBy, isNull);
      expect(format.escapedBy, isNull);
      expect(format.linesSeparatedBy, isNull);
      expect(format.nullDefinedAs, isNull);
    });

    test('the input and output formats stay separate', () {
      final transform = transformOf(
        "SELECT TRANSFORM(a) ROW FORMAT DELIMITED FIELDS TERMINATED BY '@' "
        "USING 'cat' AS (a) ROW FORMAT DELIMITED FIELDS TERMINATED BY ','",
      );
      final input = transform.inputRowFormat! as SqlDelimitedRowFormat;
      final output = transform.outputRowFormat! as SqlDelimitedRowFormat;
      expect(input.fieldsTerminatedBy, '@');
      expect(output.fieldsTerminatedBy, ',');
    });

    test('a line terminator other than newline is rejected', () {
      expectRejected(
        'SELECT TRANSFORM(a) ROW FORMAT DELIMITED '
        "LINES TERMINATED BY '@' USING 'cat'",
      );
    });

    test('the SERDE form is rejected for a transform', () {
      expectRejected(
        "SELECT TRANSFORM(a) ROW FORMAT SERDE 'org.example.Serde' "
        "USING 'cat'",
      );
      expectRejected(
        "SELECT TRANSFORM(a) ROW FORMAT SERDE 'org.example.Serde' "
        "WITH SERDEPROPERTIES ('a'='b', c='d') USING 'cat'",
      );
    });
  });

  group('record reader and writer', () {
    test('both decoded scripts are carried', () {
      final transform = transformOf(
        "SELECT TRANSFORM(a) RECORDWRITER 'write.sh' USING 'cat' "
        "RECORDREADER 'read.sh'",
      );
      expect(transform.recordWriter, 'write.sh');
      expect(transform.recordReader, 'read.sh');
    });

    test('a missing script is rejected', () {
      expectRejected('SELECT TRANSFORM(a) USING');
      expectRejected("SELECT TRANSFORM(a) RECORDWRITER USING 'cat'");
    });
  });

  group('ordinary select is unchanged', () {
    test('a function named transform stays a function call', () {
      final parsed = parseOk('SELECT transform(a, x -> x + 1) FROM t');
      expect(parsed.ast!.body, isA<SqlSelect>());
      final item = parsed.ast!.select.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlFunctionCall>());
    });

    test('a WITH body that contains a transform parses', () {
      final parsed = parseOk(
        'WITH temp AS ('
        "SELECT TRANSFORM(a) USING 'cat' AS (b string) FROM t"
        ') SELECT b FROM temp',
      );
      final withBody = parsed.ast!.body as SqlWith;
      expect(withBody.ctes.single.query.body, isA<SqlTransform>());
    });
  });
}
