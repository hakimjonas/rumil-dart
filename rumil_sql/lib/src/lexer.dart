/// Character-level lexing for the Spark SQL subset.
///
/// The unit of composition is a token *parser*, not a token stream: every
/// grammar position calls the token parser it expects, and the parser
/// matches the source text directly. Two consequences shape this file.
///
/// 1. Strings, numbers, and quoted identifiers are recognized as atomic
///    spans, so the grammar never sees their interior characters.
/// 2. Keywords are contextual. A bare word is matched by
///    [keywordToken] at the position that expects a keyword, and by
///    [identifierToken] at the position that expects a name. Spark's
///    `nonReserved` rule requires this: most keywords are legal
///    identifiers.
///
/// ## Trivia
///
/// Trivia is *leading*: every lexeme parser consumes the whitespace and
/// comments that precede it, and the [eofToken] parser consumes whatever
/// precedes end of input. Each lexeme becomes one [SqlSyn.token] tree whose
/// children are the trivia tokens followed by the significant token. So
/// every input character belongs to exactly one leaf, and
/// `GreenNodeOps.toSource` over a complete parse reproduces the input.
library;

import 'package:rumil/rumil.dart';

import 'tokens.dart';

/// One classified token: its kind and raw source text.
///
/// Produced by [tokenizeSql], which is a lexical view used by tests and by
/// tooling. The parser does not consume [SqlToken]s.
final class SqlToken {
  /// The token's classification.
  final SqlTok kind;

  /// The exact source text the token covers.
  final String text;

  /// Creates a token.
  const SqlToken(this.kind, this.text);

  @override
  String toString() => 'SqlToken($kind, "${_preview(text)}")';
}

String _preview(String text) =>
    text.length > 12 ? '${text.substring(0, 12)}...' : text;

/// All operator, punctuation, and delimiter symbols in the subset, mapped to
/// their token kinds.
///
/// A symbol's kind is lexical, not grammatical: `star` covers both
/// multiplication and the select-list star.
const Map<String, SqlTok> sqlSymbols = {
  '<=>': SqlTok.nullSafeEq,
  '<=': SqlTok.lteq,
  '<>': SqlTok.neq,
  '>=': SqlTok.gteq,
  '!=': SqlTok.neq,
  '!': SqlTok.bang,
  '==': SqlTok.eq,
  '||': SqlTok.concat,
  '::': SqlTok.doubleColon,
  '<': SqlTok.lt,
  '>': SqlTok.gt,
  '=': SqlTok.eq,
  '->': SqlTok.arrow,
  '=>': SqlTok.fatArrow,
  '|': SqlTok.pipe,
  '|>': SqlTok.operatorPipe,
  '&': SqlTok.amp,
  '^': SqlTok.caret,
  '~': SqlTok.tilde,
  '+': SqlTok.plus,
  '-': SqlTok.minus,
  '*': SqlTok.star,
  '/': SqlTok.slash,
  '%': SqlTok.percent,
  '(': SqlTok.lparen,
  ')': SqlTok.rparen,
  '[': SqlTok.lbracket,
  ']': SqlTok.rbracket,
  ',': SqlTok.comma,
  '.': SqlTok.dot,
  ';': SqlTok.semicolon,
  ':': SqlTok.colon,
};

/// The `WS` character set of `SqlBaseLexer.g4`, as a dispatch string.
const String _wsSet =
    ' \t\n\f\r\u000B\u00A0\u1680'
    '\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200A'
    '\u2028\u202F\u205F\u3000';

final RegExp _letterRe = RegExp(r'^\p{L}$', unicode: true);

bool _isWsChar(String c) => _wsSet.contains(c);

bool _isWordChar(String c) {
  final cu = c.codeUnitAt(0);
  if (cu == 0x5F) return true; // _
  if (cu < 0x80) {
    return (cu >= 0x30 && cu <= 0x39) ||
        (cu >= 0x41 && cu <= 0x5A) ||
        (cu >= 0x61 && cu <= 0x7A);
  }
  return _letterRe.hasMatch(c);
}

bool _isDigit(String c) => c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;

bool _allDigits(String text) {
  for (var i = 0; i < text.length; i++) {
    if (!_isDigit(text[i])) return false;
  }
  return true;
}

Parser<ParseError, String> _chars(
  bool Function(String) pred,
  String expected,
) => satisfy(pred, expected).many1.capture;

// ---- Trivia ----

final Parser<ParseError, String> _wsRun = _chars(_isWsChar, 'whitespace');

/// `--` to end of line, with the grammar's `\` + newline continuation. The
/// final newline is part of the comment, as in `SqlBaseLexer.g4`.
final Parser<ParseError, String> _lineCommentRun =
    string('--')
        .skipThen(
          (string('\\\n') |
                  satisfy((c) => c != '\r' && c != '\n', 'comment char'))
              .many,
        )
        .thenSkip(char('\r').optional)
        .thenSkip(char('\n').optional)
        .capture;

/// `/* ... */`, non-greedy.
///
/// TODO(sql-spike): `/*+ ... */` is a hint in Spark (`HENT_START`), not a
/// comment. The spike consumes hints as ordinary block comments; hints need
/// their own token kind and a grammar position before they can be
/// preserved as structure.
final Parser<ParseError, String> _blockCommentRun = string('/*').flatMap(
  (open) => _blockCommentBody.flatMap(
    (body) => string('*/').map((close) => '$open$body$close'),
  ),
);

final Parser<ParseError, String> _blockCommentBody = defer(() {
  final element =
      _blockCommentRun |
      string('*/').notFollowedBy.skipThen(satisfy((_) => true, 'comment char'));
  return element.many.map((parts) => parts.join());
});

final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _triviaToken =
    firstCharChoice<GreenToken<SqlTok, SqlSyn>>({
      _wsSet: _wsRun.map((t) => GreenToken(SqlTok.ws, t)),
      '-': _lineCommentRun.map((t) => GreenToken(SqlTok.lineComment, t)),
      '/': _blockCommentRun.map((t) => GreenToken(SqlTok.blockComment, t)),
    });

/// Zero or more trivia tokens.
final Parser<ParseError, List<GreenToken<SqlTok, SqlSyn>>> triviaRun =
    _triviaToken.many;

/// Wrap a significant token with the trivia that precedes it.
Parser<ParseError, SqlGreen> lexeme(
  Parser<ParseError, GreenToken<SqlTok, SqlSyn>> token,
) => triviaRun
    .zip(token)
    .map(
      (pair) => GreenTree<SqlTok, SqlSyn>(SqlSyn.token, <SqlGreen>[
        ...pair.$1,
        pair.$2,
      ]),
    );

// ---- Words ----

final Parser<ParseError, String> _wordRun = _chars(_isWordChar, 'word');

/// Match [word] case-insensitively as a whole word, in keyword position.
///
/// There is no keyword table: a word is a keyword only where the grammar
/// asks for one, which is what Spark's `nonReserved` alternation permits.
Parser<ParseError, SqlGreen> keywordToken(String word) {
  final lower = word.toLowerCase();
  final token = _wordRun.flatMap((matched) {
    if (matched.toLowerCase() != lower) {
      return failure<ParseError, GreenToken<SqlTok, SqlSyn>>(
        CustomError('keyword "$word"', Location.zero),
      );
    }
    return succeed<ParseError, GreenToken<SqlTok, SqlSyn>>(
      GreenToken(SqlTok.keyword, matched),
    );
  });
  return lexeme(token);
}

/// A backtick-quoted identifier, with ``` `` ``` as the escaped backtick.
final Parser<ParseError, String> _backtickRun =
    (char('`').skipThen(
      (satisfy((c) => c != '`', 'identifier character') | string('``')).many,
    )).thenSkip(char('`')).capture;

/// A bare word used as a name.
final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _bareIdentifier = _wordRun
    .flatMap(
      (matched) =>
          _allDigits(matched)
              ? failure<ParseError, GreenToken<SqlTok, SqlSyn>>(
                CustomError('identifier', Location.zero),
              )
              : succeed<ParseError, GreenToken<SqlTok, SqlSyn>>(
                GreenToken(SqlTok.identifier, matched),
              ),
    );

final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _quotedIdentifier =
    _backtickRun.map((t) => GreenToken(SqlTok.identifier, t));

/// An identifier: unquoted, or backtick-quoted.
Parser<ParseError, SqlGreen> identifierToken() =>
    lexeme(_bareIdentifier | _quotedIdentifier);

/// The words in `strictNonReserved` in `SqlBaseParser.g4`.
///
/// `strictIdentifier` admits `nonReserved` in Spark's default keyword mode but
/// not these words. The table aliases use [strictIdentifierToken] to reject
/// them while keeping the 461 nonReserved names.
const Set<String> strictNonReservedWords = {
  'anti',
  'cross',
  'except',
  'full',
  'inner',
  'intersect',
  'join',
  'lateral',
  'left',
  'natural',
  'on',
  'right',
  'semi',
  'setminus',
  'union',
  'using',
};

/// Words that start or continue a query clause and cannot be a simple
/// identifier in this grammar.
///
/// Spark's default keyword mode admits almost every keyword as a bare
/// identifier, but the character-level PEG has no parse-token prediction: a
/// clause word read as a name silently moves the clause boundary. The
/// EXTRACT field and the semi-structured path name positions therefore reject
/// these words, while a backticked or bracketed-string name still accepts them.
/// The 16 [strictNonReservedWords] are not listed: the grammar admits them as
/// identifiers, and this set only covers the clause starters of the subset.
const Set<String> reservedClauseWords = {
  'select',
  'from',
  'where',
  'group',
  'having',
  'order',
  'limit',
  'offset',
  'window',
  'qualify',
  'cluster',
  'distribute',
  'sort',
  'minus',
};

final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _simpleBareIdentifier =
    _bareIdentifier.flatMap((token) {
      final lower = token.text.toLowerCase();
      return reservedClauseWords.contains(lower)
          ? failure<ParseError, GreenToken<SqlTok, SqlSyn>>(
            CustomError('simple identifier', Location.zero),
          )
          : succeed<ParseError, GreenToken<SqlTok, SqlSyn>>(token);
    });

/// A simple identifier: a backticked name or a bare word that is not a
/// reserved clause word.
///
/// Unlike [identifierToken], this rejects the words the query grammar uses to
/// start or continue a clause, and it does not accept the
/// `IDENTIFIER('...')` form. The 16 strict non-reserved words are accepted.
Parser<ParseError, SqlGreen> simpleIdentifierToken() =>
    lexeme(_simpleBareIdentifier | _quotedIdentifier);

/// A strict identifier: an unquoted name that is not in
/// [strictNonReservedWords], or any backtick-quoted name.
Parser<ParseError, SqlGreen> strictIdentifierToken() =>
    identifierToken().flatMap((green) {
      final token = significantToken(green);
      if (token == null) {
        return failure<ParseError, SqlGreen>(
          CustomError('strict identifier', Location.zero),
        );
      }
      final quoted = token.text.startsWith('`');
      if (!quoted &&
          strictNonReservedWords.contains(token.text.toLowerCase())) {
        return failure<ParseError, SqlGreen>(
          CustomError('strict identifier', Location.zero),
        );
      }
      return succeed<ParseError, SqlGreen>(green);
    });

// ---- Strings ----

final Parser<ParseError, String> _singleQuotedRun =
    char("'")
        .skipThen(
          (satisfy((c) => c != "'" && c != '\\', 'string character') |
                  char('\\').skipThen(satisfy((_) => true, 'escape')) |
                  string("''"))
              .many,
        )
        .thenSkip(char("'"))
        .capture;

final Parser<ParseError, String> _rawSingleQuotedRun =
    string("R'")
        .skipThen(satisfy((c) => c != "'", 'raw string character').many)
        .thenSkip(char("'"))
        .capture;

final Parser<ParseError, String> _rawDoubleQuotedRun =
    string('R"')
        .skipThen(satisfy((c) => c != '"', 'raw string character').many)
        .thenSkip(char('"'))
        .capture;

final Parser<ParseError, String> _doubleQuotedRun =
    char('"')
        .skipThen(
          (satisfy((c) => c != '"' && c != '\\', 'string character') |
                  string('""') |
                  char('\\').skipThen(satisfy((_) => true, 'escape')))
              .many,
        )
        .thenSkip(char('"'))
        .capture;

final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _stringToken =
    (_rawSingleQuotedRun |
            _rawDoubleQuotedRun |
            _singleQuotedRun |
            _doubleQuotedRun)
        .map((t) => GreenToken(SqlTok.string, t));

/// A string literal. Double-quoted text is a string literal here, matching
/// Spark's non-ANSI default.
Parser<ParseError, SqlGreen> stringToken() => lexeme(_stringToken);

// ---- Numbers ----

final Parser<ParseError, String> _intRun = digit().many1.capture;

final Parser<ParseError, String> _exponentRun =
    (char('e') | char('E'))
        .skipThen(oneOf('+-').optional)
        .thenSkip(digit().many1)
        .capture;

final Parser<ParseError, String> _signedExponentRun =
    (char('e') | char('E'))
        .skipThen(oneOf('+-'))
        .thenSkip(digit().many1)
        .capture;

final Parser<ParseError, String> _decimalRun =
    _intRun
        .zip(char('.').skipThen(digit().many.capture))
        .map((pair) => '${pair.$1}.${pair.$2}') |
    char('.').skipThen(digit().many1).capture;

/// Number forms that may be followed directly by a word character without
/// being absorbed into it: a form containing `.` or a signed exponent cannot
/// be extended into an identifier, so it wins the longest-match tie.
///
/// The type suffixes are the uppercase forms in `SqlBaseLexer.g4`:
/// `L`, `S`, `Y` on an integer, and `F`, `D`, `BD` on an integer or a
/// decimal/exponent form. Lowercase suffixes are not suffix tokens; `1l`
/// is one identifier, as it is in Spark.
final Parser<ParseError, String> _decimalSuffix =
    string('BD') | char('F') | char('D');

final Parser<ParseError, String> _integerSuffix =
    string('BD') | char('L') | char('S') | char('Y') | char('F') | char('D');

final Parser<ParseError, String> _decimalBody = _decimalRun
    .zip(_exponentRun.optional)
    .map((pair) => '${pair.$1}${pair.$2 ?? ''}');

final Parser<ParseError, String> _signedExponentBody = _intRun
    .zip(_signedExponentRun)
    .map((pair) => '${pair.$1}${pair.$2}');

final Parser<ParseError, String> _gluedNumberRun = (_decimalBody |
        _signedExponentBody)
    .zip(_decimalSuffix.optional)
    .map((pair) => '${pair.$1}${pair.$2 ?? ''}');

final Parser<ParseError, String> _exponentNumberRun = _intRun
    .zip(_exponentRun)
    .zip(_decimalSuffix.optional)
    .map((pair) => '${pair.$1.$1}${pair.$1.$2}${pair.$2 ?? ''}');

final Parser<ParseError, String> _integerNumberRun = _intRun
    .zip(_integerSuffix.optional)
    .map((pair) => '${pair.$1}${pair.$2 ?? ''}');

final Parser<ParseError, String> _plainNumberRun =
    _exponentNumberRun | _integerNumberRun;

final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _numberToken =
    _gluedNumberRun.map<GreenToken<SqlTok, SqlSyn>>(
      (t) => GreenToken(SqlTok.number, t),
    ) |
    _plainNumberRun
        .thenSkip(satisfy(_isWordChar, 'word character').notFollowedBy)
        .map<GreenToken<SqlTok, SqlSyn>>((t) => GreenToken(SqlTok.number, t));

final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _symbolLeaf = stringIn(
  sqlSymbols.keys.toList(),
).map((text) => GreenToken(sqlSymbols[text]!, text));

/// The leaf tokens an expression atom can start with.
///
/// Strings come first so that `R'...'` is one raw string rather than the
/// identifier `R` followed by a string. Numbers come before names because a
/// pure digit run is a number, while `123abc` is a name. `_numberToken`
/// already applies the word-character guard, so the name branch is reached
/// only when the digit run is absorbed into the name.
final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _atomLeafToken =
    _stringToken |
    _numberToken |
    _bareIdentifier |
    _quotedIdentifier |
    _symbolLeaf;

/// A numeric literal: integer, decimal, or exponent form, with an optional
/// uppercase type suffix (`1L`, `1.5F`, `1BD`).
///
/// The suffix is part of the number token, matching `SqlBaseLexer.g4`
/// (`BIGINT_LITERAL`, `SMALLINT_LITERAL`, `TINYINT_LITERAL`, `FLOAT_LITERAL`,
/// `DOUBLE_LITERAL`, `BIGDECIMAL_LITERAL`). Lowercase forms such as `1l` are
/// identifiers, as in Spark: the identifier rule is the longer match.
Parser<ParseError, SqlGreen> numberToken() => lexeme(_numberToken);

// ---- Symbols ----

/// An exact symbol, consumed as a token.
///
/// `-` and `/` are guarded against the two comment openers that share their
/// first character, so `a--b` is `a` followed by a comment, and
/// `a/*b*/c` is `a` followed by a comment then `c`.
Parser<ParseError, SqlGreen> symbolToken(String text) {
  final kind = sqlSymbols[text];
  if (kind == null) {
    throw ArgumentError.value(text, 'text', 'not a symbol in the subset');
  }
  var raw = string(text);
  if (text == '-') {
    raw = raw.thenSkip(char('-').notFollowedBy);
  } else if (text == '/') {
    raw = raw.thenSkip(char('*').notFollowedBy);
  } else if (text == '|') {
    raw = raw.thenSkip(oneOf('|>').notFollowedBy);
  } else if (text == ':') {
    raw = raw.thenSkip(char(':').notFollowedBy);
  }
  return lexeme(raw.map((t) => GreenToken(kind, t)));
}

/// Words that may start an operator pipe right side.
///
/// This is Spark's `isOperatorPipeStart` list. `FROM` is absent on purpose.
const Set<String> operatorPipeStartWords = {
  'select',
  'extend',
  'set',
  'drop',
  'as',
  'where',
  'pivot',
  'unpivot',
  'tablesample',
  'inner',
  'cross',
  'left',
  'right',
  'full',
  'natural',
  'semi',
  'anti',
  'join',
  'union',
  'except',
  'minus',
  'intersect',
  'order',
  'cluster',
  'distribute',
  'sort',
  'limit',
  'offset',
  'aggregate',
  'window',
  'lateral',
};

/// The significant token of a lexeme green, or null.
///
/// A lexeme is a [SqlSyn.token] tree whose children are leading trivia
/// followed by the significant token, so the significant token is the last
/// child. A bare [GreenToken] (as produced by a recovery path) is returned
/// as its own significant token.
GreenToken<SqlTok, SqlSyn>? significantToken(SqlGreen green) {
  if (green is GreenToken<SqlTok, SqlSyn>) return green;
  if (green is GreenTree<SqlTok, SqlSyn> && green.kind == SqlSyn.token) {
    final children = green.children;
    if (children.isEmpty) return null;
    final last = children.last;
    if (last is GreenToken<SqlTok, SqlSyn>) return last;
  }
  return null;
}

/// The significant token's text, or null.
String? significantText(SqlGreen green) => significantToken(green)?.text;

/// Whether [green] is a lexeme whose significant token is the keyword [word],
/// compared case-insensitively.
bool isKeyword(SqlGreen green, String word) {
  final token = significantToken(green);
  return token != null &&
      token.kind == SqlTok.keyword &&
      token.text.toLowerCase() == word.toLowerCase();
}

/// The end-of-input lexeme: the trivia that precedes end of input, then a
/// zero-width [SqlTok.eof] token. Fails unless the input is exhausted.
Parser<ParseError, SqlGreen> eofToken() => triviaRun
    .thenSkip(eof())
    .map(
      (trivia) => GreenTree<SqlTok, SqlSyn>(SqlSyn.token, <SqlGreen>[
        ...trivia,
        const GreenToken(SqlTok.eof, ''),
      ]),
    );

/// The leaf token parsers, with trivia excluded.
final Parser<ParseError, GreenToken<SqlTok, SqlSyn>> _lexUnit =
    _triviaToken | _atomLeafToken;

/// Tokenize all of [source] into classified tokens, trivia included.
///
/// Bare words are classified as [SqlTok.identifier] or [SqlTok.number]
/// only; keyword classification is contextual and happens in the parser, so
/// [SqlTok.keyword] never appears in this output.
Result<ParseError, List<SqlToken>> tokenizeSql(String source) => _lexUnit.many
    .thenSkip(eof())
    .map((tokens) => [for (final t in tokens) SqlToken(t.kind, t.text)])
    .run(source);
