import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('subscript', () {
    test('a column base', () {
      final expression = onlyExpression('SELECT a[0]');
      expect(expression, isA<SqlSubscript>());
      final subscript = expression as SqlSubscript;
      expect(subscript.operand, isA<SqlColumn>());
      expect((subscript.operand as SqlColumn).name.joined, 'a');
      expect(subscript.index, isA<SqlNumber>());
      expect((subscript.index as SqlNumber).raw, '0');
    });

    test('a function-call base', () {
      final subscript =
          onlyExpression('SELECT array(1, 2, 3)[5]') as SqlSubscript;
      expect(subscript.operand, isA<SqlFunctionCall>());
      expect((subscript.operand as SqlFunctionCall).name.joined, 'array');
    });

    test('a parenthesised base', () {
      final subscript = onlyExpression('SELECT (a)[0]') as SqlSubscript;
      expect(subscript.operand, isA<SqlColumn>());
    });

    test('an arithmetic base', () {
      final subscript = onlyExpression('SELECT (a + b)[0]') as SqlSubscript;
      expect(subscript.operand, isA<SqlBinary>());
    });

    test('a cast base', () {
      final subscript = onlyExpression('SELECT a::int[0]') as SqlSubscript;
      expect(subscript.operand, isA<SqlCast>());
      expect((subscript.operand as SqlCast).type.name, 'int');
    });

    test('a lambda body value', () {
      final call = onlyExpression('SELECT transform(a, x -> x[0])');
      final argument = (call as SqlFunctionCall).arguments.last;
      final lambda = argument as SqlLambda;
      expect(lambda.body, isA<SqlSubscript>());
    });

    test('an expression index', () {
      final subscript = onlyExpression('SELECT a[i + 1]') as SqlSubscript;
      expect(subscript.index, isA<SqlBinary>());
      expect((subscript.index as SqlBinary).operator, '+');
    });

    test('a comparison index', () {
      final subscript = onlyExpression('SELECT a[b = 1]') as SqlSubscript;
      final index = subscript.index as SqlBinary;
      expect(index.operator, '=');
      expect(index.left, isA<SqlColumn>());
      expect(index.right, isA<SqlNumber>());
    });

    test('a string index', () {
      final subscript = onlyExpression("SELECT m['key']") as SqlSubscript;
      expect(subscript.index, isA<SqlString>());
      expect((subscript.index as SqlString).value, 'key');
    });

    test('nested subscripts', () {
      final outer = onlyExpression('SELECT a[b[0]]') as SqlSubscript;
      final inner = outer.index as SqlSubscript;
      expect((inner.operand as SqlColumn).name.joined, 'b');
    });

    test('chained subscripts are left-associated', () {
      final second = onlyExpression('SELECT a[0][1]') as SqlSubscript;
      final first = second.operand as SqlSubscript;
      expect(first.index, isA<SqlNumber>());
      expect((first.index as SqlNumber).raw, '0');
      expect((second.index as SqlNumber).raw, '1');

      final third = onlyExpression('SELECT a[0][1][2]') as SqlSubscript;
      expect(third.operand, isA<SqlSubscript>());
      expect((third.operand as SqlSubscript).operand, isA<SqlSubscript>());
    });

    test('a cast after the subscript', () {
      final cast = onlyExpression('SELECT a[0]::int') as SqlCast;
      expect(cast.operand, isA<SqlSubscript>());
      expect(cast.type.name, 'int');
    });

    test('a collation after the subscript', () {
      final collate = onlyExpression('SELECT a[0] COLLATE utf8_lcase');
      expect(collate, isA<SqlCollate>());
      expect((collate as SqlCollate).operand, isA<SqlSubscript>());
    });

    test('a subscript after a collation', () {
      final subscript =
          onlyExpression('SELECT a COLLATE utf8_lcase[0]') as SqlSubscript;
      expect(subscript.operand, isA<SqlCollate>());
    });
  });

  group('dereference', () {
    test('a computed base produces a field access', () {
      final expression = onlyExpression('SELECT a[0].f');
      expect(expression, isA<SqlDereference>());
      final dereference = expression as SqlDereference;
      expect(dereference.field, 'f');
      expect(dereference.base, isA<SqlSubscript>());
    });

    test('a function-call base', () {
      final dereference = onlyExpression('SELECT f(x).f') as SqlDereference;
      expect(dereference.base, isA<SqlFunctionCall>());
      expect(dereference.field, 'f');
    });

    test('a parenthesised arithmetic base', () {
      final dereference = onlyExpression('SELECT (a + b).f') as SqlDereference;
      expect(dereference.base, isA<SqlBinary>());
    });

    test('a cast base', () {
      final dereference = onlyExpression('SELECT a::int.f') as SqlDereference;
      expect(dereference.base, isA<SqlCast>());
    });

    test('a chained dereference on a computed base', () {
      final outer = onlyExpression('SELECT a[0].b.c');
      final dereference = outer as SqlDereference;
      expect(dereference.field, 'c');
      expect(dereference.base, isA<SqlDereference>());
      expect((dereference.base as SqlDereference).field, 'b');
    });

    test('a column base merges into the column name', () {
      final parenthesised = onlyExpression('SELECT (st).z');
      expect(parenthesised, isA<SqlColumn>());
      expect((parenthesised as SqlColumn).name.joined, 'st.z');

      final bare = onlyExpression('SELECT st.z') as SqlColumn;
      expect(bare.name.joined, 'st.z');
      expect(parenthesised.name, bare.name);
    });

    test('a backticked field', () {
      final dereference = onlyExpression('SELECT a[0].`f`') as SqlDereference;
      expect(dereference.field, 'f');
    });

    test('an identifier-lite field', () {
      final dereference =
          onlyExpression("SELECT a[0].IDENTIFIER('f')") as SqlDereference;
      expect(dereference.field, 'f');
    });

    test('an identifier-lite field is single-part', () {
      expectRejected("SELECT a[0].IDENTIFIER('a.b')");
    });

    test('a name then a subscript', () {
      final subscript = onlyExpression('SELECT a.f[0]') as SqlSubscript;
      expect(subscript.operand, isA<SqlColumn>());
      expect((subscript.operand as SqlColumn).name.joined, 'a.f');
    });

    test('a subscript then a dereference, then a subscript', () {
      final subscript = onlyExpression('SELECT a[0].f[1]') as SqlSubscript;
      expect(subscript.operand, isA<SqlDereference>());
    });
  });

  group('rejections', () {
    test('an empty index', () {
      expectRejected('SELECT a[]');
    });

    test('a missing closing bracket', () {
      expectRejected('SELECT a[0');
    });

    test('a missing index', () {
      expectRejected('SELECT a[ ]');
    });

    test('a boolean connective is not a value expression', () {
      expectRejected('SELECT a[b AND c]');
    });

    test('a missing field', () {
      expectRejected('SELECT a[0].');
    });

    test('an incomplete colon path rejects', () {
      expectRejected('SELECT v:');
      expectRejected('SELECT v:*');
    });
  });

  group('round-trip', () {
    test('subscript chains', () {
      const source = 'SELECT a[0][1], b[i + 1], m[\'key\'] FROM t';
      expect(GreenNodeOps.toSource(parseOk(source).green), source);
    });

    test('dereference chains', () {
      const source = 'SELECT a[0].f, (st).z, a.f[0] FROM t';
      expect(GreenNodeOps.toSource(parseOk(source).green), source);
    });
  });
}
