import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExpression expressionOf(String source) => onlyExpression(source);

SqlBinaryLiteral binaryOf(String source) =>
    expressionOf(source) as SqlBinaryLiteral;

void expectRejected(String source) {
  final result = parseSql(source);
  expect(result, isNot(isA<Success<ParseError, SqlParsed>>()), reason: source);
  final errors = switch (result) {
    Failure(:final errorThunk) => errorThunk(),
    Partial(:final errorThunk) => errorThunk(),
    _ => const <ParseError>[],
  };
  expect(errors, isNotEmpty, reason: source);
  expect(
    errors.any((error) => error.location.offset > 0),
    isTrue,
    reason: 'the rejection must be located: $source',
  );
}

void main() {
  group('decode', () {
    test('empty, even, odd, and mixed case', () {
      const cases = <String, List<int>>{
        "X''": [],
        "X'00'": [0x00],
        "X'4561736F6E'": [0x45, 0x61, 0x73, 0x6F, 0x6E],
        "X'1'": [0x01],
        "X'A'": [0x0A],
        "X'ABC'": [0x0A, 0xBC],
        "X'001F'": [0x00, 0x1F],
        "x'00'": [0x00],
        'X "00"': [0x00],
        "X '00'": [0x00],
      };
      for (final entry in cases.entries) {
        expect(
          binaryOf('SELECT ${entry.key}').bytes,
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('raw keeps the source spelling', () {
      final literal = binaryOf("SELECT X '00'");
      expect(literal.raw, "X '00'");
      expect(
        GreenNodeOps.toSource(parseOk("SELECT X '00'").green),
        "SELECT X '00'",
      );
    });
  });

  group('positions', () {
    test('select item with an alias', () {
      final select = parseOk("SELECT X'00' AS b").ast!.select;
      final item = select.items.single as SqlExpressionItem;
      expect(item.expression, isA<SqlBinaryLiteral>());
      expect(item.alias, 'b');
    });

    test('function argument', () {
      final call = expressionOf("SELECT f(X'01')") as SqlFunctionCall;
      expect(call.arguments.single, isA<SqlBinaryLiteral>());
    });

    test('VALUES row', () {
      final query = parseOk("SELECT * FROM VALUES (X'00'), (X'01') AS t(b)");
      final select = query.ast!.select;
      final table = select.from!.relations.single as SqlInlineTable;
      expect((table.rows[0].single as SqlBinaryLiteral).bytes, [0x00]);
    });

    test('IN list', () {
      final inList =
          parseOk("SELECT 1 WHERE X'01' IN (X'01', X'02')").ast!.select.where
              as SqlIn;
      expect(inList.operand, isA<SqlBinaryLiteral>());
      expect(inList.values, everyElement(isA<SqlBinaryLiteral>()));
    });

    test('CAST operand', () {
      final cast = expressionOf("SELECT CAST(X'00' AS STRING)") as SqlCast;
      expect(cast.operand, isA<SqlBinaryLiteral>());
    });

    test('unary operand', () {
      final unary = expressionOf("SELECT +X'1'") as SqlUnary;
      expect(unary.operator, '+');
      expect(unary.operand, isA<SqlBinaryLiteral>());
    });

    test('comparison chain', () {
      final binary =
          expressionOf("SELECT X'01' = X'01' AND X'02' <> X'03'") as SqlBinary;
      expect(binary.operator, 'AND');
      expect((binary.left as SqlBinary).left, isA<SqlBinaryLiteral>());
    });

    test('pipe SELECT group by', () {
      final query =
          parseOk("TABLE t |> SELECT x, count(*) GROUP BY X'01'").ast!;
      final op = (query.body as SqlPipe).operator as SqlPipeSelect;
      final grouping = op.groupBy.single as SqlGroupingExpression;
      expect(grouping.expression, isA<SqlBinaryLiteral>());
    });

    test('pipe AGGREGATE group by', () {
      final query = parseOk("TABLE t |> AGGREGATE sum(x) GROUP BY X'01'").ast!;
      final op = (query.body as SqlPipe).operator as SqlPipeAggregate;
      final grouping = op.groupBy.single as SqlGroupingExpression;
      expect(grouping.expression, isA<SqlBinaryLiteral>());
    });

    test('subquery', () {
      final subquery =
          parseOk(
                "SELECT * FROM (SELECT X'00') q",
              ).ast!.select.from!.relations.single
              as SqlSubquery;
      expect(
        ((subquery.query.body as SqlSelect).items.single as SqlExpressionItem)
            .expression,
        isA<SqlBinaryLiteral>(),
      );
    });
  });

  group('rejections', () {
    test('invalid hex is located', () {
      expectRejected("SELECT X'XuZ'");
      expectRejected("SELECT X'0g'");
      expectRejected("SELECT X' 00'");
    });

    test('an unsupported type constructor is still rejected', () {
      expectRejected("SELECT foo 'bar'");
    });

    test('no string concatenation after X', () {
      expectRejected("SELECT X'00' '11'");
    });
  });

  group('bare identifier', () {
    test('X alone remains a column', () {
      expect(expressionOf('SELECT X'), isA<SqlColumn>());
      expect(expressionOf('SELECT X + 1'), isA<SqlBinary>());
    });
  });
}
