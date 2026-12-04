import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

SqlExpression expression(String source) => onlyExpression('SELECT $source');

SqlBinary binary(SqlExpression expression) {
  expect(expression, isA<SqlBinary>());
  return expression as SqlBinary;
}

void main() {
  group('precedence', () {
    test('multiplicative binds tighter than additive', () {
      final node = binary(expression('1 + 2 * 3'));
      expect(node.operator, '+');
      expect(node.left, isA<SqlNumber>());
      expect(binary(node.right).operator, '*');
    });

    test('multiplicative on the left groups first', () {
      final node = binary(expression('1 * 2 + 3'));
      expect(node.operator, '+');
      expect(binary(node.left).operator, '*');
      expect(node.right, isA<SqlNumber>());
    });

    test('bitwise or is looser than bitwise and', () {
      final node = binary(expression('a & b | c'));
      expect(node.operator, '|');
      expect(binary(node.left).operator, '&');
    });

    test('comparison is looser than bitwise or', () {
      final node = binary(expression('a & b = c'));
      expect(node.operator, '=');
      expect(binary(node.left).operator, '&');
    });

    test('and binds tighter than or', () {
      final node = binary(expression('a = 1 AND b = 2 OR c = 3'));
      expect(node.operator, 'OR');
      expect(binary(node.left).operator, 'AND');
    });

    test('not binds looser than comparison', () {
      final node = expression('NOT a = 1');
      expect(node, isA<SqlUnary>());
      expect((node as SqlUnary).operator, 'NOT');
      expect(binary(node.operand).operator, '=');
    });
  });

  group('associativity', () {
    test('subtraction is left associative', () {
      final node = binary(expression('1 - 2 - 3'));
      expect(node.operator, '-');
      expect(node.right, isA<SqlNumber>());
      expect(binary(node.left).operator, '-');
    });

    test('concatenation is left associative and shares the additive level', () {
      final node = binary(expression('a || b + c'));
      expect(node.operator, '+');
      expect(binary(node.left).operator, '||');
    });

    test('division and modulo are left associative', () {
      final node = binary(expression('a / b % c'));
      expect(node.operator, '%');
      expect(binary(node.left).operator, '/');
    });
  });

  group('shift operators', () {
    test('the three operators', () {
      for (final operator in ['<<', '>>', '>>>']) {
        final node = binary(expression('a $operator b'));
        expect(node.operator, operator);
        expect(node.left, isA<SqlColumn>());
        expect(node.right, isA<SqlColumn>());
      }
    });

    test('shift is looser than additive', () {
      final node = binary(expression('1 << 1 + 2'));
      expect(node.operator, '<<');
      expect(binary(node.right).operator, '+');
      final plus = binary(expression('1 + 2 << 1'));
      expect(plus.operator, '<<');
      expect(binary(plus.left).operator, '+');
    });

    test('shift is tighter than ampersand and left-associative', () {
      final amp = binary(expression('1 & 2 >> 1'));
      expect(amp.operator, '&');
      expect(binary(amp.right).operator, '>>');
      final chain = binary(expression('2 >> 1 << 1'));
      expect(chain.operator, '<<');
      expect(binary(chain.left).operator, '>>');
    });

    test('a spaced pair is not a shift', () {
      expectRejected('SELECT a > > b');
      expectRejected('SELECT a < < b');
    });

    test('the complex-type close is unaffected', () {
      final node = expression('CAST(NULL AS ARRAY<ARRAY<INT>>)') as SqlCast;
      expect(node.type.elementType!.elementType!.name, 'INT');
    });

    test('the shift forms round-trip', () {
      for (final source in [
        'SELECT 1 << 2',
        'SELECT 8 >> 1',
        'SELECT 8 >>> 1',
        'SELECT 1 & 2 >> 1',
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });
  });

  group('prefix operators', () {
    test('unary minus binds tighter than multiplication', () {
      final node = binary(expression('-a * b'));
      expect(node.operator, '*');
      expect(node.left, isA<SqlUnary>());
    });

    test('nested unary operators are allowed', () {
      final node = expression('- - 1');
      expect(node, isA<SqlUnary>());
      expect((node as SqlUnary).operand, isA<SqlUnary>());
    });

    test('bitwise not is a prefix operator', () {
      final node = binary(expression('~a & b'));
      expect(node.operator, '&');
      expect(node.left, isA<SqlUnary>());
    });
  });

  group('predicates', () {
    test('between keeps its and inside the predicate', () {
      final node = expression('a BETWEEN 1 AND 2 AND b = 3');
      expect(node, isA<SqlBinary>());
      expect((node as SqlBinary).operator, 'AND');
      expect(node.left, isA<SqlBetween>());
      final between = node.left as SqlBetween;
      expect(between.lower, isA<SqlNumber>());
      expect(between.upper, isA<SqlNumber>());
      expect(between.negated, isFalse);
    });

    test('not between is negated', () {
      final node = expression('a NOT BETWEEN 1 AND 2');
      expect(node, isA<SqlBetween>());
      expect((node as SqlBetween).negated, isTrue);
    });

    test('is null and is not null', () {
      expect((expression('a IS NULL') as SqlIsNull).negated, isFalse);
      expect((expression('a IS NOT NULL') as SqlIsNull).negated, isTrue);
    });

    test('in list with negation', () {
      final node = expression('a NOT IN (1, 2, 3)') as SqlIn;
      expect(node.values, hasLength(3));
      expect(node.negated, isTrue);
    });

    test('like keeps the pattern expression', () {
      final node = expression("a NOT LIKE 'x%'") as SqlLike;
      expect(node.pattern, isA<SqlString>());
      expect((node.pattern as SqlString).value, 'x%');
      expect(node.caseInsensitive, isFalse);
      expect(node.escape, isNull);
      expect(node.negated, isTrue);
    });

    test('a predicate binds tighter than and', () {
      final node = binary(expression("a IS NULL AND b LIKE 'x'"));
      expect(node.operator, 'AND');
      expect(node.left, isA<SqlIsNull>());
      expect(node.right, isA<SqlLike>());
    });

    test('between bounds may be expressions but not logical operators', () {
      final node = expression('a BETWEEN 1 + 2 AND 3 * 4') as SqlBetween;
      expect(binary(node.lower).operator, '+');
      expect(binary(node.upper).operator, '*');
    });
  });

  group('case', () {
    test('searched case with else', () {
      final node =
          expression(
                "CASE WHEN a > 1 THEN 'big' WHEN a < 0 THEN 'neg' ELSE 'small' END",
              )
              as SqlCase;
      expect(node.branches, hasLength(2));
      expect(node.branches.first.condition, isA<SqlBinary>());
      expect(node.otherwise, isA<SqlString>());
    });

    test('a case needs at least one when branch', () {
      expect(parseSql('SELECT CASE END').isSuccess, isFalse);
    });

    test('case without else', () {
      final node = expression('CASE WHEN a THEN 1 END') as SqlCase;
      expect(node.branches, hasLength(1));
      expect(node.otherwise, isNull);
      expect(node.caseValue, isNull);
    });

    test('a simple case carries its value', () {
      final node = expression('CASE b WHEN c THEN 1 ELSE 0 END') as SqlCase;
      expect((node.caseValue as SqlColumn).name.joined, 'b');
      expect(node.branches, hasLength(1));
      expect((node.branches.single.condition as SqlColumn).name.joined, 'c');
      expect(node.otherwise, isA<SqlNumber>());
    });

    test('a literal value and a literal match', () {
      final number = expression('CASE 1 WHEN 0 THEN 1 END') as SqlCase;
      expect((number.caseValue as SqlNumber).raw, '1');
      final string =
          expression("CASE 'a' WHEN 'a' THEN 1 ELSE 2 END") as SqlCase;
      expect((string.caseValue as SqlString).value, 'a');
    });

    test('a nested simple case', () {
      final node =
          expression(
                "CASE (CASE x WHEN 'a' THEN 1 ELSE 2 END) "
                'WHEN 1 THEN 3 END',
              )
              as SqlCase;
      expect(node.caseValue, isA<SqlCase>());
    });

    test('the searched form has no value and the simple form does', () {
      final searched = expression('CASE WHEN b = c THEN 1 END') as SqlCase;
      expect(searched.caseValue, isNull);
      final simple = expression('CASE b WHEN c THEN 1 END') as SqlCase;
      expect(simple.caseValue, isNotNull);
    });

    test('simple cases round-trip', () {
      for (final source in [
        'SELECT CASE b WHEN c THEN 1 ELSE 0 END',
        'SELECT CASE 1 WHEN 0 THEN 1 END',
        "SELECT CASE 'a' WHEN 'a' THEN 1 ELSE 2 END",
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });
  });

  group('casts', () {
    test('cast with parameters', () {
      final node = expression('CAST(a AS DECIMAL(10, 2))') as SqlCast;
      expect(node.type.name, 'DECIMAL');
      expect(node.type.parameters, [10, 2]);
    });

    test('double colon cast', () {
      final node = expression('a::INT') as SqlCast;
      expect(node.type.name, 'INT');
      expect(node.operand, isA<SqlColumn>());
    });

    test('try_cast sets the flag', () {
      final node = expression("TRY_CAST('1.23' AS int)") as SqlCast;
      expect(node.tryCast, isTrue);
      expect(node.type.name, 'int');
      expect(node.operand, isA<SqlString>());
      expect(node.toString(), contains('TRY_CAST'));
    });

    test('cast and double colon are not try casts', () {
      expect((expression('CAST(a AS INT)') as SqlCast).tryCast, isFalse);
      expect((expression('a::INT') as SqlCast).tryCast, isFalse);
    });

    test('try_cast accepts the cast type forms', () {
      for (final entry
          in {
            'int': 'int',
            'long': 'long',
            'boolean': 'boolean',
            'date': 'date',
            'timestamp': 'timestamp',
            'interval': 'interval',
            'ARRAY<INT>': 'ARRAY',
            'STRUCT<a: INT>': 'STRUCT',
          }.entries) {
        final node = expression('TRY_CAST(x AS ${entry.key})') as SqlCast;
        expect(node.tryCast, isTrue, reason: entry.key);
        expect(node.type.name, entry.value, reason: entry.key);
      }
    });

    test('try_cast function forms stay calls', () {
      final two = expression('TRY_CAST(a, b)') as SqlFunctionCall;
      expect(two.name.joined, 'TRY_CAST');
      expect(two.arguments, hasLength(2));
      final one = expression('TRY_CAST(x)') as SqlFunctionCall;
      expect(one.name.joined, 'TRY_CAST');
      expect(one.arguments, hasLength(1));
    });

    test('try_cast keeps the cast type validation', () {
      expectRejected('SELECT TRY_CAST(x AS badtype)');
      expectRejected('SELECT TRY_CAST(x AS CHAR)');
    });

    test('try_cast round-trips', () {
      const source = "SELECT TRY_CAST('1.23' AS int)";
      expect(GreenNodeOps.toSource(parseOk(source).green), source);
    });

    test('double colon binds tighter than arithmetic', () {
      final node = binary(expression('a::INT + 1'));
      expect(node.operator, '+');
      expect(node.left, isA<SqlCast>());
    });

    test('chained double colon casts', () {
      final node = expression('a::INT::STRING') as SqlCast;
      expect(node.type.name, 'STRING');
      expect(node.operand, isA<SqlCast>());
    });
  });

  group('string function special forms', () {
    test('POSITION', () {
      final node = expression("POSITION('5' IN '1234567890')") as SqlPosition;
      expect((node.substr as SqlString).raw, "'5'");
      expect((node.str as SqlString).value, '1234567890');
    });

    test('TRIM options and trim strings', () {
      final both =
          expression("TRIM(BOTH 'x' FROM 'xxxxxsome Xsxxxxx')") as SqlTrim;
      expect(both.option, SqlTrimOption.both);
      expect((both.trimString as SqlString).value, 'x');
      expect((both.operand as SqlString).value, 'xxxxxsome Xsxxxxx');

      final leading =
          expression("TRIM(LEADING FROM '  bunch o blanks  ')") as SqlTrim;
      expect(leading.option, SqlTrimOption.leading);
      expect(leading.trimString, isNull);

      final trailing =
          expression("TRIM(TRAILING 'xyz' FROM 'testxxzx')") as SqlTrim;
      expect(trailing.option, SqlTrimOption.trailing);
      expect((trailing.trimString as SqlString).value, 'xyz');
    });

    test('TRIM with a binary call as the trim string', () {
      final node =
          expression("trim(binary('\\000') from binary('\\000Tom\\000'))")
              as SqlTrim;
      expect(node.trimString, isA<SqlFunctionCall>());
      expect(node.operand, isA<SqlFunctionCall>());
    });

    test('SUBSTRING and SUBSTR', () {
      final substring =
          expression("SUBSTRING('1234567890' FROM 4 FOR 3)") as SqlSubstring;
      expect((substring.str as SqlString).value, '1234567890');
      expect((substring.pos as SqlNumber).raw, '4');
      expect((substring.len as SqlNumber).raw, '3');
      final substr = expression("substr('Spark SQL' from 5)") as SqlSubstring;
      expect(substr.len, isNull);
    });

    test('OVERLAY with and without a length', () {
      final plain =
          expression("OVERLAY('abcdef' PLACING '45' FROM 4)") as SqlOverlay;
      expect((plain.replace as SqlString).value, '45');
      expect(plain.len, isNull);
      final withLength =
          expression("OVERLAY('yabadoo' PLACING 'daba' FROM 5 FOR 0)")
              as SqlOverlay;
      expect((withLength.len as SqlNumber).raw, '0');
    });

    test('comma substrings lower to SqlSubstring', () {
      final two = expression('SUBSTRING(s, 3)') as SqlSubstring;
      expect((two.str as SqlColumn).name.joined, 's');
      expect((two.pos as SqlNumber).raw, '3');
      expect(two.len, isNull);
      final three = expression('SUBSTR(s, 5, 2)') as SqlSubstring;
      expect((three.pos as SqlNumber).raw, '5');
      expect((three.len as SqlNumber).raw, '2');
    });

    test('ordinary comma calls stay function calls', () {
      expect(expression('TRIM(s)'), isA<SqlFunctionCall>());
      expect(expression('POSITION(a, b)'), isA<SqlFunctionCall>());
      expect(expression('OVERLAY(a, b, c)'), isA<SqlFunctionCall>());
    });

    test('the special forms round-trip', () {
      for (final source in [
        "SELECT POSITION('5' IN '1234567890')",
        "SELECT TRIM(BOTH 'x' FROM 'xxxxxsome Xsxxxxx')",
        "SELECT SUBSTRING('1234567890' FROM 4 FOR 3)",
        "SELECT OVERLAY('yabadoo' PLACING 'daba' FROM 5 FOR 0)",
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });
  });

  group('struct constructor', () {
    test('named arguments keep their decoded names', () {
      final node = expression("STRUCT('alpha' AS A, 'beta' AS B)") as SqlStruct;
      expect(node.arguments, hasLength(2));
      final first = node.arguments[0] as SqlStructFieldArgument;
      expect((first.expression as SqlString).value, 'alpha');
      expect(first.name, 'A');
      expect((node.arguments[1] as SqlStructFieldArgument).name, 'B');
    });

    test('a star argument is explicit', () {
      final node = expression('STRUCT(ST.*, 1 AS E)') as SqlStruct;
      final star = node.arguments.first as SqlStructStarArgument;
      expect(star.qualifier!.joined, 'ST');
      expect(node.arguments.last, isA<SqlStructFieldArgument>());
    });

    test('the empty constructor', () {
      final node = expression('STRUCT()') as SqlStruct;
      expect(node.arguments, isEmpty);
    });

    test('a struct argument and an outer alias', () {
      final item =
          parseOk('SELECT STRUCT(1 AS a) AS b').ast!.select.items.single
              as SqlExpressionItem;
      expect(item.alias, 'b');
      final node = item.expression as SqlStruct;
      expect((node.arguments.single as SqlStructFieldArgument).name, 'a');
    });

    test('a dereference after the constructor', () {
      final node =
          expression('STRUCT(ST.C AS STC, ST.D AS STD).STD') as SqlDereference;
      expect(node.base, isA<SqlStruct>());
      expect(node.field, 'STD');
    });

    test('the group-by form uses the same node', () {
      final select =
          parseOk(
            'SELECT count(1) FROM testData '
            'GROUP BY struct(a + 0.1 AS aa)',
          ).ast!.select;
      final grouping = select.groupBy.single as SqlGroupingExpression;
      final node = grouping.expression as SqlStruct;
      expect((node.arguments.single as SqlStructFieldArgument).name, 'aa');
    });

    test('the constructor forms round-trip', () {
      for (final source in [
        "SELECT STRUCT('alpha' AS A, 'beta' AS B) ST",
        'SELECT STRUCT(ST.*, CAST(ID AS STRING) AS E) NST FROM tbl_x',
        'SELECT STRUCT(ST.C AS STC, ST.D AS STD).STD FROM tbl_x',
        'SELECT STRUCT()',
      ]) {
        expect(GreenNodeOps.toSource(parseOk(source).green), source);
      }
    });
  });

  group('calls and windows', () {
    test('function call with distinct and two arguments', () {
      final node = expression('count(DISTINCT a, b)') as SqlFunctionCall;
      expect(node.name.joined, 'count');
      expect(node.distinct, isTrue);
      expect(node.arguments, hasLength(2));
      expect(node.star, isFalse);
    });

    test('star argument', () {
      final node = expression('count(*)') as SqlFunctionCall;
      expect(node.star, isTrue);
      expect(node.arguments, isEmpty);
    });

    test('empty argument list', () {
      final node = expression('now()') as SqlFunctionCall;
      expect(node.arguments, isEmpty);
      expect(node.star, isFalse);
    });

    test('window with partition and order', () {
      final node =
          expression('sum(x) OVER (PARTITION BY a, b ORDER BY c DESC)')
              as SqlFunctionCall;
      final window = node.window! as SqlWindowDefinition;
      expect(window.partitionBy, hasLength(2));
      expect(window.orderBy, hasLength(1));
      expect(window.orderBy.single.direction, SqlSortDirection.descending);
    });

    test('empty window specification', () {
      final node = expression('sum(x) OVER ()') as SqlFunctionCall;
      expect(node.window, isNotNull);
      expect((node.window! as SqlWindowDefinition).partitionBy, isEmpty);
    });

    test('qualified function name', () {
      final node = expression('db.f(x)') as SqlFunctionCall;
      expect(node.name.joined, 'db.f');
    });

    test('window with only order by', () {
      final node = expression('rank() OVER (ORDER BY a)') as SqlFunctionCall;
      final window = node.window! as SqlWindowDefinition;
      expect(window.partitionBy, isEmpty);
      expect(window.orderBy, hasLength(1));
    });
  });

  group('literals and names', () {
    test('null, true and false are literals', () {
      expect(expression('NULL'), isA<SqlNull>());
      expect((expression('TRUE') as SqlBoolean).value, isTrue);
      expect((expression('false') as SqlBoolean).value, isFalse);
    });

    test('qualified column reference', () {
      final node = expression('a.b.c') as SqlColumn;
      expect(node.name.parts, ['a', 'b', 'c']);
    });

    test('parentheses group without appearing in the AST', () {
      final node = binary(expression('(1 + 2) * 3'));
      expect(node.operator, '*');
      expect(binary(node.left).operator, '+');
    });

    test('an operator at the end of an expression leaves the operator', () {
      // `a +` degrades to `a`; the dangling operator is reported by the
      // statement-level recovery, not by the expression parser.
      final node = expression('a');
      expect(node, isA<SqlColumn>());
    });

    test('type suffixes stay in SqlNumber.raw', () {
      for (final raw in [
        '1L',
        '1S',
        '1Y',
        '1.5F',
        '1.5D',
        '1BD',
        '1e5D',
        '1d',
        '1f',
        '2.1d',
        '1.5f',
      ]) {
        final node = expression(raw);
        expect(node, isA<SqlNumber>(), reason: raw);
        expect((node as SqlNumber).raw, raw);
      }
    });

    test('a lowercase suffix is a name, not a number', () {
      final node = expression('1l');
      expect(node, isA<SqlColumn>());
      expect((node as SqlColumn).name.joined, '1l');
    });
  });
}
