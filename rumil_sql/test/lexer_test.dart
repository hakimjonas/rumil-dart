import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import 'helpers.dart';

List<SqlToken> lexOk(String source) {
  final result = tokenizeSql(source);
  expect(result, isA<Success<ParseError, List<SqlToken>>>(), reason: '$result');
  return result.valueOrNull!;
}

List<SqlTok> kindsOf(String source) => [
  for (final token in lexOk(source)) token.kind,
];

void main() {
  group('keywords are contextual', () {
    test('every casing parses and keeps its source text', () {
      for (final keyword in ['SELECT', 'select', 'SeLeCt']) {
        final parsed = parseOk('$keyword 1');
        final document = parsed.green as GreenTree<SqlTok, SqlSyn>;
        final query = document.children.first as GreenTree<SqlTok, SqlSyn>;
        final statement = query.children.first as GreenTree<SqlTok, SqlSyn>;
        final selectClause =
            statement.children.first as GreenTree<SqlTok, SqlSyn>;
        final lexeme = selectClause.children.first as GreenTree<SqlTok, SqlSyn>;
        expect(lexeme.kind, SqlSyn.token);
        final leaf = lexeme.children.last as GreenToken<SqlTok, SqlSyn>;
        expect(leaf.kind, SqlTok.keyword);
        expect(leaf.text, keyword);
      }
    });

    test(
      'tokenizeSql classifies bare words as identifiers, never keywords',
      () {
        expect(kindsOf('select'), [SqlTok.identifier]);
      },
    );

    test('nonReserved words work as identifiers', () {
      final parsed = parseOk('SELECT from, date, key, value, year FROM t');
      final statement = parsed.ast!;
      expect(statement.select.items, hasLength(5));
      expect(
        [
          for (final item in statement.select.items)
            if (item is SqlExpressionItem)
              (item.expression as SqlColumn).name.joined,
        ],
        ['from', 'date', 'key', 'value', 'year'],
      );
    });

    test('a keyword must match as a whole word', () {
      // `selected` is a name, not SELECT plus `ed`.
      expect(parseOk('SELECT selected').ast!.select.items, hasLength(1));
    });
  });

  group('identifiers', () {
    test('backtick-quoted identifiers keep their source text', () {
      final tokens = lexOk('`a``b`');
      expect(tokens, hasLength(1));
      expect(tokens.single.kind, SqlTok.identifier);
      expect(tokens.single.text, '`a``b`');
    });

    test('doubled backticks decode to one backtick in the AST', () {
      final parsed = parseOk('SELECT `a``b` FROM t');
      final column =
          (parsed.ast!.select.items.single as SqlExpressionItem).expression;
      expect(column, isA<SqlColumn>());
      expect((column as SqlColumn).name.joined, 'a`b');
    });

    test('a digit run followed by letters is an identifier', () {
      expect(kindsOf('123abc'), [SqlTok.identifier]);
    });

    test('a pure digit run is a number', () {
      expect(kindsOf('123'), [SqlTok.number]);
    });

    test('a word may contain digits and underscores', () {
      expect(kindsOf('a_1_b'), [SqlTok.identifier]);
    });
  });

  group('strings', () {
    test('doubled quote escape is preserved in the green text', () {
      expect(lexOk("'it''s'").single.text, "'it''s'");
    });

    test('doubled quote escape decodes to one quote', () {
      final parsed = parseOk("SELECT 'it''s'");
      final literal =
          (parsed.ast!.select.items.single as SqlExpressionItem).expression;
      expect(literal, isA<SqlString>());
      expect((literal as SqlString).value, "it's");
    });

    test(r'backslash quote escape decodes to one quote', () {
      final parsed = parseOk(r"SELECT 'it\'s'");
      final literal =
          (parsed.ast!.select.items.single as SqlExpressionItem).expression;
      expect((literal as SqlString).value, "it's");
    });

    test(r'\n decodes to a newline', () {
      final parsed = parseOk(r"SELECT 'a\nb'");
      final literal =
          (parsed.ast!.select.items.single as SqlExpressionItem).expression;
      expect((literal as SqlString).value, 'a\nb');
    });

    test('raw strings keep backslashes verbatim', () {
      final parsed = parseOk(r"SELECT R'a\nb'");
      final literal =
          (parsed.ast!.select.items.single as SqlExpressionItem).expression;
      expect((literal as SqlString).value, r'a\nb');
    });

    test('a string may contain SQL punctuation and keywords', () {
      expect(lexOk("'SELECT * FROM t;'").single.kind, SqlTok.string);
    });
  });

  group('comments', () {
    test('line comment runs to the newline and includes it', () {
      final tokens = lexOk('a -- note\nb');
      expect(tokens.map((t) => t.kind), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.lineComment,
        SqlTok.identifier,
      ]);
      expect(tokens[2].text, '-- note\n');
    });

    test('block comment is one token', () {
      final tokens = lexOk('/* a\nb */');
      expect(tokens.single.kind, SqlTok.blockComment);
      expect(tokens.single.text, '/* a\nb */');
    });

    test('a hint is HENT_START, its statements, and HENT_END', () {
      expect(kindsOf('/*+ BROADCAST(t) */'), [
        SqlTok.hentStart,
        SqlTok.ws,
        SqlTok.identifier,
        SqlTok.lparen,
        SqlTok.identifier,
        SqlTok.rparen,
        SqlTok.ws,
        SqlTok.hentEnd,
      ]);
    });

    test('nested block comments are one token', () {
      final tokens = lexOk('/* a /* b */ c */');
      expect(tokens.single.kind, SqlTok.blockComment);
      expect(tokens.single.text, '/* a /* b */ c */');
    });

    test('a closed nested comment parses', () {
      const source = 'SELECT 1 /* a /* b */ c */';
      final parsed = parseOk(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
    });

    test('an unclosed nested comment fails at the opener', () {
      final result = parseSql('SELECT 1 /* a /* b */');
      expect(result, isA<Failure<ParseError, SqlParsed>>());
      final failure = result as Failure<ParseError, SqlParsed>;
      expect(failure.errors, isNotEmpty);
      expect(failure.errors.first.location.offset, 9);
    });

    test('comment markers appear in the green tree and round-trip', () {
      const source = 'SELECT /* a */ 1 -- b\nFROM t /* c */';
      final parsed = parseOk(source);
      expect(GreenNodeOps.toSource(parsed.green), source);
    });
  });

  group('numbers', () {
    test('integer, decimal, leading-dot, and exponent forms', () {
      expect(kindsOf('1 1.5 .5 1e3 1E+3 1.5e-3'), [
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
      ]);
    });

    test('a signed exponent wins over the identifier run', () {
      expect(kindsOf('1e+5abc'), [SqlTok.number, SqlTok.identifier]);
    });

    test('an unsigned exponent merges into the identifier run', () {
      expect(kindsOf('1e5abc'), [SqlTok.identifier]);
    });

    test('a decimal followed by letters stays a number', () {
      expect(kindsOf('1.5abc'), [SqlTok.number, SqlTok.identifier]);
    });

    test('uppercase type suffixes are part of the number token', () {
      expect(kindsOf('1L 1S 1Y 1.5F 1.5D 1BD 1e5D 1e+5BD'), [
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
      ]);
    });

    test('the lowercase integer suffixes stay identifiers', () {
      // No corpus statement gives a lowercase `l`, `s`, or `y` integer a
      // numeric suffix, so `1l`, `1s`, `1y`, and `1bd` stay identifiers.
      expect(kindsOf('1l 1s 1y 1bd'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
    });

    test('the lowercase floating suffixes are part of the number token', () {
      expect(kindsOf('1d 1f 2.1d 1.5f 1e5d'), [
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
        SqlTok.ws,
        SqlTok.number,
      ]);
    });

    test('a lowercase suffix on a glued decimal is one token', () {
      expect(kindsOf('1.5f 2.1d'), [SqlTok.number, SqlTok.ws, SqlTok.number]);
    });
  });

  group('symbols', () {
    test('multi-character operators are matched longest first', () {
      expect(kindsOf('<=> <= <> != == || ::'), [
        SqlTok.nullSafeEq,
        SqlTok.ws,
        SqlTok.lteq,
        SqlTok.ws,
        SqlTok.neq,
        SqlTok.ws,
        SqlTok.neq,
        SqlTok.ws,
        SqlTok.eq,
        SqlTok.ws,
        SqlTok.concat,
        SqlTok.ws,
        SqlTok.doubleColon,
      ]);
    });

    test('arrows are two-character tokens', () {
      expect(kindsOf('-> =>'), [SqlTok.arrow, SqlTok.ws, SqlTok.fatArrow]);
      expect(kindsOf('a->b'), [
        SqlTok.identifier,
        SqlTok.arrow,
        SqlTok.identifier,
      ]);
      expect(kindsOf('a=>b'), [
        SqlTok.identifier,
        SqlTok.fatArrow,
        SqlTok.identifier,
      ]);
    });

    test('a spaced minus and greater-than stay separate tokens', () {
      expect(kindsOf('a - > b'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.minus,
        SqlTok.ws,
        SqlTok.gt,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
      expect(kindsOf('a - - b'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.minus,
        SqlTok.ws,
        SqlTok.minus,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
    });

    test('the comparison operators are unchanged', () {
      expect(kindsOf('a >= b'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.gteq,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
      expect(kindsOf('a == b'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.eq,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
      expect(kindsOf('a = b'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.eq,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
    });

    test('a minus that opens a comment is not a minus token', () {
      expect(kindsOf('a--b'), [SqlTok.identifier, SqlTok.lineComment]);
    });

    test('a slash that opens a comment is not a slash token', () {
      expect(kindsOf('a/*b*/c'), [
        SqlTok.identifier,
        SqlTok.blockComment,
        SqlTok.identifier,
      ]);
    });

    test('unrecognized text fails lexing', () {
      expect(tokenizeSql('a # b'), isA<Failure<ParseError, List<SqlToken>>>());
    });

    test('a bare bang is one token and != stays one token', () {
      expect(kindsOf('!a'), [SqlTok.bang, SqlTok.identifier]);
      expect(kindsOf('a != b'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.neq,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
      expect(kindsOf('a ! b'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.bang,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
    });

    test('colon is one token and :: stays one token', () {
      expect(kindsOf('a:b'), [
        SqlTok.identifier,
        SqlTok.colon,
        SqlTok.identifier,
      ]);
      expect(kindsOf('a::int'), [
        SqlTok.identifier,
        SqlTok.doubleColon,
        SqlTok.identifier,
      ]);
      expect(kindsOf('a : b'), [
        SqlTok.identifier,
        SqlTok.ws,
        SqlTok.colon,
        SqlTok.ws,
        SqlTok.identifier,
      ]);
    });

    test('a colon inside a string literal is part of the literal', () {
      expect(kindsOf("'12:00'"), [SqlTok.string]);
    });

    test('brackets are single-character tokens', () {
      expect(kindsOf('a[0]'), [
        SqlTok.identifier,
        SqlTok.lbracket,
        SqlTok.number,
        SqlTok.rbracket,
      ]);
      expect(kindsOf('[]'), [SqlTok.lbracket, SqlTok.rbracket]);
    });

    test('brackets do not disturb the angle-bracket symbols', () {
      // ARRAY<INT> stays the type syntax, not a subscript.
      expect(kindsOf('ARRAY<INT>'), [
        SqlTok.identifier,
        SqlTok.lt,
        SqlTok.identifier,
        SqlTok.gt,
      ]);
      expect(kindsOf('<= >= <> != ::'), [
        SqlTok.lteq,
        SqlTok.ws,
        SqlTok.gteq,
        SqlTok.ws,
        SqlTok.neq,
        SqlTok.ws,
        SqlTok.neq,
        SqlTok.ws,
        SqlTok.doubleColon,
      ]);
    });
  });
}
