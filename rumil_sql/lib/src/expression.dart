/// Expression grammar for the Spark SQL subset.
///
/// The ladder, loosest binding first, follows `SqlBaseParser.g4`'s
/// precedence order for `booleanExpression`, `valueExpression`, and
/// `primaryExpression`:
///
/// | level | operators                                   |
/// |-------|---------------------------------------------|
/// | 1     | `OR`                                        |
/// | 2     | `AND`                                       |
/// | 3     | prefix `NOT`                                |
/// | 4     | `IS [NOT] NULL`, `[NOT] BETWEEN`, `[NOT] IN`, `[NOT] LIKE` |
/// | 5     | `=`, `==`, `!=`, `<>`, `<`, `<=`, `>`, `>=`, `<=>`, `DIV`... comparison |
/// | 6     | `\|`                                        |
/// | 7     | `^`                                         |
/// | 8     | `&`                                         |
/// | 9     | `<<`, `>>`, `>>>`                           |
/// | 10    | `+`, `-`, `\|\|`                            |
/// | 11    | `*`, `/`, `%`, `DIV`                        |
/// | 12    | prefix `-`, `+`, `~`                        |
/// | 13    | postfix `::`                                |
///
/// ## Two deviations from the charter, both forced by the substrate
///
/// 1. **Binary levels use `chainl1`, not `pratt`.** Pratt's infix combiners
///    receive only the two operands (`combinators.dart`, `_compileGetOp`:
///    `Mapped(symbol, (_) => PrattOpInfix(...))`), so the operator token has
///    no path into the tree and the green tree would lose the operator's
///    characters. With `chainl1` the operator parser returns a closure that
///    captures its own token green.
/// 2. **`BETWEEN ... AND ...` needs no masking.** The lower and upper bounds
///    are parsed at the comparison level, where `AND` is unreachable: `AND`
///    lives two layers above. The predicate layer is therefore *below* `AND`
///    in the ladder, and the `AND` inside BETWEEN can only be consumed by the
///    BETWEEN rule.
library;

import 'package:rumil/rumil.dart';

import 'ast.dart';
import 'lexer.dart';
import 'params.dart';
import 'tokens.dart';
import 'validation.dart';

/// A parser producing one green node.
typedef SqlGreenParser = Parser<ParseError, SqlGreen>;

/// A parser producing a flat list of green nodes.
typedef SqlGreenListParser = Parser<ParseError, List<SqlGreen>>;

/// A function folding an operator's green and two operand greens into a
/// binary node.
typedef SqlBinaryFolder = SqlGreen Function(SqlGreen left, SqlGreen right);

/// A function building a predicate node from its left operand and the
/// optional `NOT` keyword that preceded the predicate word.
typedef SqlPredicateBuilder =
    SqlGreen Function(SqlGreen operand, SqlGreen? notKeyword);

/// Words that end a bare alias.
///
/// Spark decides whether a trailing word is an alias by parse-token
/// prediction over its `nonReserved` set, which a character-level PEG does
/// not have. The substitute is this stop set: a bare alias may be any
/// identifier except a word that introduces a clause or continues an
/// expression. The set applies only to bare aliases; an `AS` alias consumes
/// any [identifierToken], with no stop set.
const Set<String> aliasStopWords = {
  'and',
  'anti',
  'as',
  'asc',
  'between',
  'cluster',
  'cross',
  'desc',
  'distinct',
  'distribute',
  'else',
  'end',
  'except',
  'from',
  'full',
  'group',
  'having',
  'in',
  'inner',
  'intersect',
  'is',
  'join',
  'lateral',
  'left',
  'like',
  'limit',
  'minus',
  'natural',
  'not',
  'offset',
  'on',
  'or',
  'order',
  'outer',
  'over',
  'partition',
  'qualify',
  'right',
  'select',
  'semi',
  'sort',
  'then',
  'union',
  'using',
  'values',
  'when',
  'where',
  'window',
};

/// Expression and atom parsers for one dialect.
final class SqlExpressions {
  /// Builds the expression parsers for [dialect].
  ///
  /// The [query] provider breaks the cycle between the expression grammar
  /// and the statement grammar: a subquery in an expression is parsed by the
  /// statement's own `query` parser, resolved lazily through `defer`.
  SqlExpressions(
    this.dialect,
    this._query, {
    this.flags = const SqlParserFlags(),
  });

  /// The dialect these parsers were built for. No rule diverges between
  /// [SqlDialect.spark] and [SqlDialect.databricks] yet.
  final SqlDialect dialect;

  /// The parser configuration flags.
  final SqlParserFlags flags;

  /// Provides the statement-level query parser.
  final SqlGreenParser Function() _query;

  /// The full expression parser.
  late final SqlGreenParser expression = _or;

  // ---- Logical layers ----

  late final SqlGreenParser _or = _foldLeft(_and, _keywordOperator('or'));

  late final SqlGreenParser _and = _foldLeft(_not, _keywordOperator('and'));

  late final SqlGreenParser _not =
      _keyword('not')
          .zip(defer<ParseError, SqlGreen>(() => _not))
          .map<SqlGreen>(
            (pair) =>
                GreenTree<SqlTok, SqlSyn>(SqlSyn.unaryExpr, [pair.$1, pair.$2]),
          ) |
      symbolToken('!')
          .zip(defer<ParseError, SqlGreen>(() => _not))
          .map<SqlGreen>(
            (pair) =>
                GreenTree<SqlTok, SqlSyn>(SqlSyn.unaryExpr, [pair.$1, pair.$2]),
          ) |
      _exists |
      _predicate;

  /// `EXISTS (query)`.
  late final SqlGreenParser _exists = sqlNode(SqlSyn.existsExpr, [
    singlePart(_keyword('exists')),
    singlePart(symbolToken('(')),
    singlePart(defer<ParseError, SqlGreen>(_query)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  // ---- Predicates ----

  late final SqlGreenParser _predicate = defer(() => _comparison).flatMap(
    (left) => _predicateTail.optional.map(
      (tail) => tail == null ? left : tail(left, null),
    ),
  );

  late final Parser<ParseError, SqlPredicateBuilder> _predicateTail =
      _isNullTail |
      _isBooleanTail |
      _isDistinctTail |
      _negatedTail |
      _plainTail;

  late final Parser<ParseError, SqlPredicateBuilder> _isNullTail = _keyword(
    'is',
  ).zip(_keyword('not').optional).zip(_keyword('null')).map((pair) {
    final (isToken, notToken) = pair.$1;
    final nullToken = pair.$2;
    return (SqlGreen operand, SqlGreen? notKeyword) =>
        GreenTree<SqlTok, SqlSyn>(SqlSyn.isNullExpr, [
          operand,
          isToken,
          if (notToken != null) notToken,
          nullToken,
        ]);
  });

  /// `IS [NOT] TRUE|FALSE|UNKNOWN`.
  late final Parser<ParseError, SqlPredicateBuilder> _isBooleanTail = _keyword(
    'is',
  ).flatMap(
    (isToken) => _keyword('not').optional.flatMap(
      (notToken) => _booleanValueKeyword.map(
        (valueToken) =>
            (SqlGreen operand, SqlGreen? ignored) => GreenTree<SqlTok, SqlSyn>(
              SqlSyn.isBooleanExpr,
              [operand, isToken, if (notToken != null) notToken, valueToken],
            ),
      ),
    ),
  );

  late final SqlGreenParser _booleanValueKeyword =
      _keyword('true') | _keyword('false') | _keyword('unknown');

  /// `IS [NOT] DISTINCT FROM right`.
  late final Parser<ParseError, SqlPredicateBuilder> _isDistinctTail = _keyword(
    'is',
  ).flatMap(
    (isToken) => _keyword('not').optional.flatMap(
      (notToken) => _keyword('distinct').flatMap(
        (distinctToken) => _keyword('from').flatMap(
          (fromToken) => defer<ParseError, SqlGreen>(() => _comparison).map(
            (right) =>
                (SqlGreen operand, SqlGreen? ignored) =>
                    GreenTree<SqlTok, SqlSyn>(SqlSyn.isDistinctExpr, [
                      operand,
                      isToken,
                      if (notToken != null) notToken,
                      distinctToken,
                      fromToken,
                      right,
                    ]),
          ),
        ),
      ),
    ),
  );

  late final Parser<ParseError, SqlPredicateBuilder> _negatedTail = _keyword(
    'not',
  ).flatMap(
    (notToken) => _plainBody.map(
      (body) =>
          (SqlGreen operand, SqlGreen? ignored) => body(operand, notToken),
    ),
  );

  late final Parser<ParseError, SqlPredicateBuilder> _plainTail = _plainBody
      .map(
        (body) => (SqlGreen operand, SqlGreen? ignored) => body(operand, null),
      );

  late final Parser<ParseError, SqlPredicateBuilder> _plainBody =
      _betweenBody | _inBody | _rlikeBody | _likeBody;

  late final Parser<ParseError, SqlPredicateBuilder> _betweenBody = _keyword(
    'between',
  ).flatMap(
    (betweenToken) => defer(() => _comparison).flatMap(
      (lower) => _keyword('and').flatMap(
        (andToken) => defer(() => _comparison).map(
          (upper) =>
              (SqlGreen operand, SqlGreen? notKeyword) =>
                  GreenTree<SqlTok, SqlSyn>(SqlSyn.betweenExpr, [
                    operand,
                    if (notKeyword != null) notKeyword,
                    betweenToken,
                    lower,
                    andToken,
                    upper,
                  ]),
        ),
      ),
    ),
  );

  late final Parser<ParseError, SqlPredicateBuilder> _inBody = _keyword(
    'in',
  ).flatMap(
    (inToken) => symbolToken('(').flatMap(
      (open) =>
          _inSubqueryBody(inToken, open) |
          _inWildcardBody(inToken, open) |
          _predicateValueList.map(
            (parts) =>
                (SqlGreen operand, SqlGreen? notKeyword) =>
                    GreenTree<SqlTok, SqlSyn>(SqlSyn.inExpr, [
                      operand,
                      if (notKeyword != null) notKeyword,
                      inToken,
                      open,
                      ...parts,
                    ]),
          ),
    ),
  );

  /// `expr [NOT] IN (*)`, where the star is the sole list item. The close
  /// paren must be real, so `IN (*, 1)` falls through to the list parser and
  /// rejects.
  Parser<ParseError, SqlPredicateBuilder> _inWildcardBody(
    SqlGreen inToken,
    SqlGreen open,
  ) => starExpressionParser.flatMap(
    (star) => symbolToken(')').map(
      (close) =>
          (SqlGreen operand, SqlGreen? notKeyword) =>
              GreenTree<SqlTok, SqlSyn>(SqlSyn.inExpr, [
                operand,
                if (notKeyword != null) notKeyword,
                inToken,
                open,
                star,
                close,
              ]),
    ),
  );

  Parser<ParseError, SqlPredicateBuilder> _inSubqueryBody(
    SqlGreen inToken,
    SqlGreen open,
  ) => defer<ParseError, SqlGreen>(_query).flatMap(
    (query) =>
        !_isCleanQuery(query)
            ? failure<ParseError, SqlPredicateBuilder>(
              CustomError('subquery', Location.zero),
            )
            : expectToken(SqlTok.rparen, symbolToken(')')).map(
              (close) =>
                  (SqlGreen operand, SqlGreen? notKeyword) =>
                      GreenTree<SqlTok, SqlSyn>(SqlSyn.inSubquery, [
                        operand,
                        if (notKeyword != null) notKeyword,
                        inToken,
                        open,
                        query,
                        close,
                      ]),
            ),
  );

  /// `[NOT] LIKE|ILIKE pattern [ESCAPE string]`, or a quantified list.
  late final Parser<ParseError, SqlPredicateBuilder> _likeBody =
      (_keyword('like') | _keyword('ilike')).flatMap(
        (keywordToken) => _likeQuantifierAhead.flatMap(
          (quantified) =>
              quantified
                  ? _quantifiedLikeBody(keywordToken)
                  : _plainLikeBody(keywordToken),
        ),
      );

  /// Whether `(ANY|SOME|ALL) (` follows. A column named `all` without a
  /// following `(` stays the plain pattern.
  late final Parser<ParseError, bool> _likeQuantifierAhead =
      (triviaRun
          .thenSkip(_keyword('any') | _keyword('some') | _keyword('all'))
          .thenSkip(symbolToken('('))
          .lookAhead
          .map((_) => true)) |
      succeed<ParseError, bool>(false);

  late final SqlGreenParser _likeQuantifier =
      _keyword('any') | _keyword('some') | _keyword('all');

  /// `(ANY|SOME|ALL) (expr, ...)`.
  Parser<ParseError, SqlPredicateBuilder> _quantifiedLikeBody(
    SqlGreen keywordToken,
  ) => _likeQuantifier.flatMap(
    (quantifierToken) => symbolToken('(').flatMap(
      (open) => _predicateValueList.map(
        (parts) =>
            (SqlGreen operand, SqlGreen? notKeyword) =>
                GreenTree<SqlTok, SqlSyn>(SqlSyn.quantifiedLikeExpr, [
                  operand,
                  if (notKeyword != null) notKeyword,
                  keywordToken,
                  quantifierToken,
                  open,
                  ...parts,
                ]),
      ),
    ),
  );

  /// `expr (',' expr)* )`. The close token is the last element.
  ///
  /// Spark admits an empty list in the grammar but rejects it at parse time
  /// (`INVALID_SQL_SYNTAX.EMPTY_IN_PREDICATE` for `IN ()` and
  /// `_LEGACY_ERROR_TEMP_0064` for the empty quantified list), and the pinned
  /// corpus labels the forms as parser rejections. The parser rejects them too.
  late final Parser<ParseError, List<SqlGreen>> _predicateValueList = greenSeq([
    singlePart(defer(() => expression)),
    manyParts(pairParts(symbolToken(','), defer(() => expression))),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `pattern [ESCAPE string]`.
  ///
  /// The escape literal must decode to exactly one character. The pinned
  /// parser suite rejects `''`, `'##'`, and `'"/'`, so the parser does too.
  Parser<ParseError, SqlPredicateBuilder> _plainLikeBody(
    SqlGreen keywordToken,
  ) => defer<ParseError, SqlGreen>(() => _comparison).flatMap(
    (pattern) =>
        _keyword('escape').zip(stringToken()).optional.flatMap((escape) {
          if (escape != null) {
            final raw = significantText(escape.$2) ?? '';
            if (sqlStringValue(raw).runes.length != 1) {
              return failure<ParseError, SqlPredicateBuilder>(
                CustomError('escape must be one character', Location.zero),
              ).expect('one-character escape');
            }
          }
          return succeed<ParseError, SqlPredicateBuilder>(
            (SqlGreen operand, SqlGreen? notKeyword) =>
                GreenTree<SqlTok, SqlSyn>(SqlSyn.likeExpr, [
                  operand,
                  if (notKeyword != null) notKeyword,
                  keywordToken,
                  pattern,
                  if (escape != null) escape.$1,
                  if (escape != null) escape.$2,
                ]),
          );
        }),
  );

  /// `[NOT] RLIKE pattern`.
  late final Parser<ParseError, SqlPredicateBuilder> _rlikeBody = _keyword(
    'rlike',
  ).flatMap(
    (rlikeToken) => defer<ParseError, SqlGreen>(() => _comparison).map(
      (pattern) =>
          (SqlGreen operand, SqlGreen? notKeyword) => GreenTree<SqlTok, SqlSyn>(
            SqlSyn.rlikeExpr,
            [operand, if (notKeyword != null) notKeyword, rlikeToken, pattern],
          ),
    ),
  );

  // ---- Comparison and bitwise layers ----

  late final SqlGreenParser _comparison = _foldLeft(
    _bitOr,
    _symbolOperator(['<=>', '<=', '>=', '<>', '!=', '==', '=', '<', '>']),
  );

  late final SqlGreenParser _bitOr = _foldLeft(_bitXor, _bitOrOperator);

  /// `|`, unless the next word starts an operator pipe right side.
  late final Parser<ParseError, SqlBinaryFolder> _bitOrOperator = symbolToken(
    '|',
  ).flatMap(
    (operator) => pipeStartAhead.flatMap(
      (isPipeStart) =>
          isPipeStart
              ? failure<ParseError, SqlBinaryFolder>(
                CustomError('pipe operator', Location.zero),
              )
              : succeed<ParseError, SqlBinaryFolder>(
                (left, right) => _binaryNode(operator, left, right),
              ),
    ),
  );

  /// Whether the next significant word starts an operator pipe right side.
  late final Parser<ParseError, bool> pipeStartAhead =
      (triviaRun
          .thenSkip(
            choice<ParseError, SqlGreen>([
              for (final word in operatorPipeStartWords) _keyword(word),
            ]),
          )
          .lookAhead
          .map((_) => true)) |
      succeed<ParseError, bool>(false);

  late final SqlGreenParser _bitXor = _foldLeft(
    _bitAnd,
    _symbolOperator(['^']),
  );

  late final SqlGreenParser _bitAnd = _foldLeft(_shift, _symbolOperator(['&']));

  /// `<<`, `>>`, and `>>>`, looser than additive and tighter than `&`.
  late final SqlGreenParser _shift = _foldLeft(
    _additive,
    _symbolOperator(['>>>', '>>', '<<']),
  );

  // ---- Arithmetic layers ----

  late final SqlGreenParser _additive = _foldLeft(
    _multiplicative,
    _symbolOperator(['||', '+', '-']),
  );

  late final SqlGreenParser _multiplicative = _foldLeft(
    _unary,
    _symbolOperator(['*', '/', '%']) | _keywordOperator('div'),
  );

  late final SqlGreenParser _unary =
      _symbolChoice(['-', '+', '~'])
          .zip(defer<ParseError, SqlGreen>(() => _unary))
          .map<SqlGreen>(
            (pair) =>
                GreenTree<SqlTok, SqlSyn>(SqlSyn.unaryExpr, [pair.$1, pair.$2]),
          ) |
      _postfixCast;

  // ---- Postfix cast and primaries ----

  late final SqlGreenParser _postfixCast = _primary.flatMap(
    (operand) => (_castSuffix |
            _collateSuffix |
            _subscriptSuffix |
            _dereferenceSuffix |
            _semiStructuredSuffix)
        .many
        .map((suffixes) {
          var node = operand;
          for (final suffix in suffixes) {
            node = suffix(node);
          }
          return node;
        }),
  );

  late final Parser<ParseError, SqlGreen Function(SqlGreen)> _castSuffix =
      symbolToken('::')
          .zip(typeNameParser)
          .map(
            (pair) =>
                (SqlGreen operand) => GreenTree<SqlTok, SqlSyn>(
                  SqlSyn.castExpr,
                  [operand, pair.$1, pair.$2],
                ),
          );

  late final Parser<ParseError, SqlGreen Function(SqlGreen)> _collateSuffix =
      _keyword('collate')
          .zip(qualifiedNameParser)
          .map(
            (pair) =>
                (SqlGreen operand) => GreenTree<SqlTok, SqlSyn>(
                  SqlSyn.collateExpr,
                  [operand, pair.$1, pair.$2],
                ),
          );

  /// `[ index ]` on any primary.
  ///
  /// The index is a `valueExpression`, which is the comparison level of the
  /// ladder: a comparison is allowed (`a[b = 1]`), while `AND` and the other
  /// boolean connectives sit above it and are not consumed (`a[b AND c]`
  /// rejects). The `defer` keeps the cycle between this suffix and the
  /// primary rule lazy.
  late final Parser<ParseError, SqlGreen Function(SqlGreen)> _subscriptSuffix =
      symbolToken('[')
          .zip(defer<ParseError, SqlGreen>(() => _comparison))
          .zip(symbolToken(']'))
          .map((pair) {
            final (open, index) = pair.$1;
            final close = pair.$2;
            return (SqlGreen operand) => GreenTree<SqlTok, SqlSyn>(
              SqlSyn.subscript,
              [operand, open, index, close],
            );
          });

  /// `. field` on any primary.
  ///
  /// The field is the identifier-lite form: a bare name, a backticked name, or
  /// `IDENTIFIER('...')` with the single-part rule. A qualified field
  /// (`a[0].b.c`) is two chained dereferences.
  late final Parser<ParseError, SqlGreen Function(SqlGreen)>
  _dereferenceSuffix = symbolToken('.')
      .zip(identifierNameParser)
      .map(
        (pair) =>
            (SqlGreen operand) => GreenTree<SqlTok, SqlSyn>(
              SqlSyn.dereference,
              [operand, pair.$1, pair.$2],
            ),
      );

  /// `: path`, the semi-structured extraction.
  ///
  /// The path is a postfix like `::`, `[]`, and `.`, and it consumes its own
  /// brackets and dots, so `a:b[0].c` keeps `[0].c` in the path.
  late final Parser<ParseError, SqlGreen Function(SqlGreen)>
  _semiStructuredSuffix = symbolToken(':')
      .zip(_semiStructuredPath)
      .map(
        (pair) =>
            (SqlGreen operand) => GreenTree<SqlTok, SqlSyn>(
              SqlSyn.semiStructuredExtract,
              [operand, pair.$1, pair.$2],
            ),
      );

  /// `jsonPathFirstPart (jsonPathParts)*`.
  ///
  /// The path is greedy and commits: a following `.` or `[` that is not a
  /// legal path part fails the extraction instead of becoming a dereference or
  /// subscript on the path result.
  late final SqlGreenParser _semiStructuredPath = sqlNode(
    SqlSyn.semiStructuredPath,
    [_jsonPathFirstPart, manyParts(_jsonPathPart)],
  ).flatMap(
    (path) => _pathTokenAhead.flatMap(
      (invalid) =>
          invalid
              ? failure<ParseError, SqlGreen>(
                CustomError('semi-structured path', Location.zero),
              ).expect('semi-structured path')
              : succeed<ParseError, SqlGreen>(path),
    ),
  );

  /// Whether an unconsumed `.` or `[` follows the path.
  late final Parser<ParseError, bool> _pathTokenAhead =
      (triviaRun
          .thenSkip(symbolToken('.') | symbolToken('['))
          .lookAhead
          .map((_) => true)) |
      succeed<ParseError, bool>(false);

  /// The first path part: a name, `['string']`, or `[integer]`.
  ///
  /// A bracketed unquoted name is not a legal first part.
  late final Parser<ParseError, List<SqlGreen>> _jsonPathFirstPart =
      identifierToken().map<List<SqlGreen>>((green) => [green]) |
      _bracketedString |
      _bracketedInteger;

  /// One later part: `. name`, `['string']`, `[integer]`, or `[name]`.
  late final Parser<ParseError, List<SqlGreen>> _jsonPathPart =
      greenSeq([singlePart(symbolToken('.')), singlePart(identifierToken())]) |
      _bracketedString |
      _bracketedInteger |
      _bracketedIdentifier;

  late final Parser<ParseError, List<SqlGreen>> _bracketedString = greenSeq([
    singlePart(symbolToken('[')),
    singlePart(stringToken()),
    singlePart(expectToken(SqlTok.rbracket, symbolToken(']'))),
  ]);

  late final Parser<ParseError, List<SqlGreen>> _bracketedInteger = greenSeq([
    singlePart(symbolToken('[')),
    singlePart(_jsonPathInteger),
    singlePart(expectToken(SqlTok.rbracket, symbolToken(']'))),
  ]);

  late final Parser<ParseError, List<SqlGreen>> _bracketedIdentifier =
      greenSeq([
        singlePart(symbolToken('[')),
        singlePart(identifierToken()),
        singlePart(expectToken(SqlTok.rbracket, symbolToken(']'))),
      ]);

  /// An unsigned integer path index.
  late final SqlGreenParser _jsonPathInteger = numberToken().flatMap((green) {
    final text = significantText(green) ?? '';
    return RegExp(r'^[0-9]+$').hasMatch(text)
        ? succeed<ParseError, SqlGreen>(green)
        : failure<ParseError, SqlGreen>(
          CustomError('integer path index', Location.zero),
        ).expect('integer path index');
  });

  /// A type name.
  ///
  /// The complex branches come first: `ARRAY`, `MAP`, and `STRUCT` with their
  /// required angle-bracket bodies, then the geospatial types with their
  /// required parameter. The interval, timestamp, and time branches come before
  /// the generic identifier branch so their units and modifiers are consumed
  /// as part of the type. A column named `date` or `interval` in a non-type
  /// position is still parsed by `_nameOrCall`; these parsers are only reached
  /// after `AS` or `::`.
  late final SqlGreenParser typeNameParser =
      _complexTypeName |
      _geospatialTypeName |
      _intervalTypeName |
      _timestampTypeName |
      _timeTypeName |
      _genericTypeName;

  /// `ARRAY`, `MAP`, or `STRUCT`, each with a required angle-bracket body.
  late final SqlGreenParser _complexTypeName =
      _arrayTypeName | _mapTypeName | _structTypeName;

  /// `name dataType [NOT NULL | ! NULL] [COMMENT '...']`.
  ///
  /// The same rule serves the transform output list and, later, DDL column
  /// definitions.
  late final SqlGreenParser colTypeParser = sqlNode(SqlSyn.colType, [
    singlePart(identifierNameParser),
    singlePart(typeNameParser),
    optionalListPart(_notNullClause),
    optionalPart(_fieldComment),
  ]);

  /// `colType, colType, ...`
  late final SqlGreenParser colTypeListParser = sqlNode(SqlSyn.colTypeList, [
    singlePart(colTypeParser),
    manyParts(pairParts(symbolToken(','), colTypeParser)),
  ]);

  /// A DDL table column: `name type [NOT NULL] [COMMENT '...']`.
  ///
  /// Spark's `colDefinition` does not accept the `! NULL` spelling here, so
  /// the shared `colType` rule (which allows it for transform output and
  /// struct fields) is not used.
  late final SqlGreenParser tableColumnParser = sqlNode(SqlSyn.colType, [
    singlePart(identifierNameParser),
    singlePart(typeNameParser),
    optionalListPart(
      greenSeq([singlePart(_keyword('not')), singlePart(_keyword('null'))]),
    ),
    optionalPart(_fieldComment),
  ]);

  /// `tableColumn, tableColumn, ...`
  late final SqlGreenParser tableColumnListParser =
      sqlNode(SqlSyn.colTypeList, [
        singlePart(tableColumnParser),
        manyParts(pairParts(symbolToken(','), tableColumnParser)),
      ]);

  /// `ARRAY<dataType>`.
  ///
  /// The body is required: a bare `ARRAY` is not a type. Spark's builder
  /// rejects it.
  late final SqlGreenParser _arrayTypeName = sqlNode(SqlSyn.typeName, [
    singlePart(_keyword('array')),
    singlePart(symbolToken('<')),
    singlePart(defer<ParseError, SqlGreen>(() => typeNameParser)),
    singlePart(expectToken(SqlTok.gt, symbolToken('>'))),
  ]);

  /// `MAP<dataType, dataType>`.
  ///
  /// The body is required: a bare `MAP` is not a type.
  late final SqlGreenParser _mapTypeName = sqlNode(SqlSyn.typeName, [
    singlePart(_keyword('map')),
    singlePart(symbolToken('<')),
    singlePart(defer<ParseError, SqlGreen>(() => typeNameParser)),
    singlePart(symbolToken(',')),
    singlePart(defer<ParseError, SqlGreen>(() => typeNameParser)),
    singlePart(expectToken(SqlTok.gt, symbolToken('>'))),
  ]);

  /// `STRUCT<>` or `STRUCT<field, ...>`.
  ///
  /// The angle brackets are required; `STRUCT<>` is the only empty form.
  late final SqlGreenParser _structTypeName = sqlNode(SqlSyn.typeName, [
    singlePart(_keyword('struct')),
    singlePart(symbolToken('<')),
    optionalListPart(_structFieldList),
    singlePart(expectToken(SqlTok.gt, symbolToken('>'))),
  ]);

  late final SqlGreenListParser _structFieldList = greenSeq([
    singlePart(_structField),
    manyParts(pairParts(symbolToken(','), _structField)),
  ]);

  /// `name ':'? dataType (('NOT' | '!') NULL)? (COMMENT '...')?`
  ///
  /// The name is required: a bare data type is not a struct field. The colon
  /// stays optional (`STRUCT<a INT>` and `STRUCT<a: INT>` are the same field).
  /// The name is a bare keyword, a backticked name, or `IDENTIFIER('...')`
  /// with the single-part rule.
  late final SqlGreenParser _structField = sqlNode(SqlSyn.complexColType, [
    singlePart(identifierNameParser),
    optionalPart(symbolToken(':')),
    singlePart(defer<ParseError, SqlGreen>(() => typeNameParser)),
    optionalListPart(_notNullClause),
    optionalPart(_fieldComment),
  ]);

  late final Parser<ParseError, List<SqlGreen>> _notNullClause = greenSeq([
    singlePart(_keyword('not') | symbolToken('!')),
    singlePart(_keyword('null')),
  ]);

  late final SqlGreenParser _fieldComment = sqlNode(SqlSyn.commentSpec, [
    singlePart(_keyword('comment')),
    singlePart(stringToken()),
  ]);

  /// `GEOGRAPHY(ANY|srid)` or `GEOMETRY(ANY|srid)`.
  late final SqlGreenParser _geospatialTypeName =
      (_keyword('geography') | _keyword('geometry')).flatMap(
        (nameToken) => symbolToken('(').flatMap(
          (open) => _geospatialParameter.flatMap(
            (parameter) => expectToken(SqlTok.rparen, symbolToken(')')).map(
              (close) => GreenTree<SqlTok, SqlSyn>(SqlSyn.typeName, [
                nameToken,
                open,
                parameter,
                close,
              ]),
            ),
          ),
        ),
      );

  late final SqlGreenParser _geospatialParameter =
      _keyword('any') | _integerTypeParameter;

  /// An unsigned integer type parameter.
  late final SqlGreenParser _integerTypeParameter = numberToken().flatMap((
    green,
  ) {
    final text = significantText(green) ?? '';
    return RegExp(r'^[0-9]+$').hasMatch(text)
        ? succeed<ParseError, SqlGreen>(green)
        : failure<ParseError, SqlGreen>(
          CustomError('integer type parameter', Location.zero),
        ).expect('integer type parameter');
  });

  late final SqlGreenParser _intervalTypeName = sqlNode(SqlSyn.typeName, [
    singlePart(_keyword('interval')),
    optionalListPart(
      greenSeq([
        singlePart(_intervalUnitInRange),
        optionalListPart(
          greenSeq([
            singlePart(_keyword('to')),
            singlePart(_intervalUnitInRange),
          ]),
        ),
      ]),
    ),
  ]);

  late final SqlGreenParser _timestampTypeName = sqlNode(SqlSyn.typeName, [
    singlePart(_keyword('timestamp')),
    optionalListPart(
      greenSeq([
            singlePart(_keyword('with')),
            singlePart(_keyword('local')),
            singlePart(_keyword('time')),
            singlePart(_keyword('zone')),
          ]) |
          greenSeq([
            singlePart(_keyword('without')),
            singlePart(_keyword('time')),
            singlePart(_keyword('zone')),
          ]),
    ),
  ]);

  late final SqlGreenParser _timeTypeName = sqlNode(SqlSyn.typeName, [
    singlePart(_keyword('time')),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(numberToken()),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('without')),
        singlePart(_keyword('time')),
        singlePart(_keyword('zone')),
      ]),
    ),
  ]);

  late final SqlGreenParser _genericTypeName = sqlNode(SqlSyn.typeName, [
    singlePart(identifierToken()),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(numberToken()),
        manyParts(pairParts(symbolToken(','), numberToken())),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('collate')),
        singlePart(qualifiedNameParser),
      ]),
    ),
  ]).flatMap(
    (green) =>
        _validated(green, validateTypeName(GreenNodeOps.toSource(green))),
  );

  late final SqlGreenParser _primary =
      _currentLike |
      constantParser |
      _caseExpression |
      _castExpression |
      _lambda |
      _parenExpression |
      _specialFunction |
      _structExpr |
      _extract |
      _datetimeUnitCall |
      _firstLastAnyValue |
      _identifierLiteCall |
      _nameOrCall;

  late final SqlGreenParser _numberLiteral = sqlNode(SqlSyn.numberLiteral, [
    singlePart(numberToken()),
  ]).flatMap((green) {
    final text = significantText(_childrenOf(green).first) ?? '';
    // `-9223372036854775808L` is one token whose magnitude exceeds Long.MAX;
    // the select item validation accepts it only with a leading minus.
    final reason =
        text == '9223372036854775808L' ? null : validateNumericLiteral(text);
    return _validated(green, reason);
  });

  /// One string token without coalescing. A double-quoted token is a string
  /// only while `doubleQuotedIdentifiers` is false.
  late final SqlGreenParser singleStringLitWithoutMarker = stringToken()
      .flatMap((green) {
        final raw = significantText(green) ?? '';
        final doubleQuoted = raw.startsWith('"') || raw.startsWith('R"');
        return doubleQuoted && flags.doubleQuotedIdentifiers
            ? failure<ParseError, SqlGreen>(
              CustomError('double-quoted string', Location.zero),
            ).expect('double-quoted string')
            : succeed<ParseError, SqlGreen>(green);
      });

  late final SqlGreenParser _nullLiteral = sqlNode(SqlSyn.nullLiteral, [
    singlePart(_keyword('null')),
  ]);

  late final SqlGreenParser _booleanLiteral = sqlNode(SqlSyn.booleanLiteral, [
    singlePart(_keyword('true') | _keyword('false')),
  ]);

  late final SqlGreenParser _typedLiteral = sqlNode(SqlSyn.typedLiteral, [
    singlePart(_literalTypeKeyword),
    singlePart(singleStringLitWithoutMarker),
  ]).flatMap((green) {
    final type = significantText(_childrenOf(green).first)?.toLowerCase() ?? '';
    final raw = significantText(_childrenOf(green).last) ?? '';
    final value = sqlStringValue(raw);
    final reason = switch (type) {
      'date' => validateDateLiteral(value),
      'time' => validateTimeLiteral(value),
      'timestamp_ntz' => validateTimestampLiteral(
        _normalizeTimestampZone(value),
        withoutTimeZone: true,
      ),
      'timestamp' || 'timestamp_ltz' => validateTimestampLiteral(
        _normalizeTimestampZone(value),
        withoutTimeZone: false,
      ),
      'interval' => validateStringIntervalLiteral(value),
      'x' => validateBinaryLiteral(value),
      _ => 'invalid typed literal',
    };
    return _validated(green, reason);
  });

  late final SqlGreenParser _literalTypeKeyword =
      _keyword('timestamp_ltz') |
      _keyword('timestamp_ntz') |
      _keyword('timestamp') |
      _keyword('interval') |
      _keyword('date') |
      _keyword('time') |
      _keyword('x');

  late final SqlGreenParser _intervalLiteral = sqlNode(SqlSyn.intervalLiteral, [
    singlePart(_keyword('interval')),
    singlePart(_intervalBody),
  ]).flatMap(
    (green) =>
        _containsParameterMarker(green) || _hasAdjacentStringLiteral(green)
            ? succeed<ParseError, SqlGreen>(green)
            : _validated(
              green,
              validateIntervalLiteral(GreenNodeOps.toSource(green)),
            ),
  );

  late final SqlGreenParser _intervalBody = _intervalRange | _intervalMulti;

  late final SqlGreenParser _intervalRange = sqlNode(SqlSyn.intervalRange, [
    singlePart(_intervalValue),
    singlePart(_intervalUnitInRange),
    singlePart(_keyword('to')),
    singlePart(_intervalUnitInRange),
  ]);

  late final SqlGreenParser _intervalMulti = sqlNode(SqlSyn.intervalMulti, [
    singlePart(_intervalPart),
    manyParts(singlePart(_intervalPart)),
  ]);

  late final SqlGreenParser _intervalPart = sqlNode(SqlSyn.intervalPart, [
    singlePart(_intervalValue),
    singlePart(_intervalUnitInMulti),
  ]);

  late final SqlGreenParser _intervalValue = sqlNode(SqlSyn.intervalValue, [
    optionalPart(symbolToken('+') | symbolToken('-')),
    singlePart(numberToken() | stringLitParser),
  ]);

  late final SqlGreenParser _intervalUnitInRange = _unitChoice(const [
    'second',
    'minute',
    'hour',
    'day',
    'month',
    'year',
  ]);

  late final SqlGreenParser _intervalUnitInMulti = _unitChoice(const [
    'nanosecond',
    'nanoseconds',
    'microsecond',
    'microseconds',
    'millisecond',
    'milliseconds',
    'second',
    'seconds',
    'minute',
    'minutes',
    'hour',
    'hours',
    'day',
    'days',
    'week',
    'weeks',
    'month',
    'months',
    'year',
    'years',
  ]);

  late final SqlGreenParser _caseExpression = sqlNode(SqlSyn.caseExpr, [
    singlePart(_keyword('case')),
    optionalPart(_caseValue),
    singlePart(_whenClause),
    manyParts(singlePart(_whenClause)),
    optionalPart(_elseClause),
    singlePart(_keyword('end')),
  ]);

  /// The simple case's value, only when the next word is not `WHEN`.
  late final SqlGreenParser _caseValue = _whenAhead.flatMap(
    (isWhen) =>
        isWhen
            ? failure<ParseError, SqlGreen>(
              CustomError('case value', Location.zero),
            )
            : defer<ParseError, SqlGreen>(() => expression),
  );

  late final Parser<ParseError, bool> _whenAhead =
      (triviaRun.thenSkip(_keyword('when')).lookAhead.map((_) => true)) |
      succeed<ParseError, bool>(false);

  late final SqlGreenParser _whenClause = sqlNode(SqlSyn.whenClause, [
    singlePart(_keyword('when')),
    singlePart(defer(() => expression)),
    singlePart(_keyword('then')),
    singlePart(defer(() => expression)),
  ]);

  late final SqlGreenParser _elseClause = sqlNode(SqlSyn.elseClause, [
    singlePart(_keyword('else')),
    singlePart(defer(() => expression)),
  ]);

  /// `CAST(expr AS type)` or `TRY_CAST(expr AS type)`.
  ///
  /// The only difference is the leading keyword. A `TRY_CAST(a, b)` or
  /// `TRY_CAST(x)` form fails this branch at the missing `AS` and falls
  /// through to the function-call branch.
  late final SqlGreenParser _castExpression = sqlNode(SqlSyn.castExpr, [
    singlePart(_keyword('cast') | _keyword('try_cast')),
    singlePart(symbolToken('(')),
    singlePart(defer(() => expression)),
    singlePart(_keyword('as')),
    singlePart(typeNameParser),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `x -> body`.
  late final SqlGreenParser _singleParameterLambda = identifierNameParser
      .flatMap(
        (parameter) => symbolToken('->').flatMap(
          (arrow) => defer<ParseError, SqlGreen>(() => expression).map(
            (body) => GreenTree<SqlTok, SqlSyn>(SqlSyn.lambda, [
              parameter,
              arrow,
              body,
            ]),
          ),
        ),
      );

  /// `(x, y, ...) -> body`, with at least two parameters.
  ///
  /// The lookahead requires the closing `)` and `->`, so the form cannot
  /// consume a parenthesised expression. The one-parameter `(x) -> body`
  /// spelling is not in the grammar and rejects.
  late final Parser<ParseError, List<SqlGreen>> _multiParameterLambdaAhead =
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(identifierNameParser),
        singlePart(symbolToken(',')),
        singlePart(identifierNameParser),
        manyParts(pairParts(symbolToken(','), identifierNameParser)),
        singlePart(symbolToken(')')),
        singlePart(symbolToken('->')),
      ]).lookAhead;

  late final SqlGreenParser _multiParameterLambda = _multiParameterLambdaAhead
      .flatMap(
        (_) => sqlNode(SqlSyn.lambda, [
          singlePart(symbolToken('(')),
          singlePart(identifierNameParser),
          manyParts(pairParts(symbolToken(','), identifierNameParser)),
          singlePart(symbolToken(')')),
          singlePart(symbolToken('->')),
          singlePart(defer<ParseError, SqlGreen>(() => expression)),
        ]),
      );

  late final SqlGreenParser _lambda =
      _multiParameterLambda | _singleParameterLambda;

  /// A quoted identifier: a backtick name, or a double-quoted name when
  /// [SqlParserFlags.doubleQuotedIdentifiers] is true.
  late final SqlGreenParser quotedIdentifier =
      backQuotedIdentifierToken() |
      (flags.doubleQuotedIdentifiers
          ? doubleQuotedStringToken()
          : failure<ParseError, SqlGreen>(
            CustomError('quoted identifier', Location.zero),
          ).expect('quoted identifier'));

  late final SqlGreenParser _quotedName = sqlNode(SqlSyn.identifierName, [
    singlePart(quotedIdentifier),
  ]);

  /// The gated `IDENTIFIER('...')` identifier clause.
  late final SqlGreenParser _identifierClauseParser =
      flags.legacyIdentifierClauseOnly
          ? failure<ParseError, SqlGreen>(
            CustomError('identifier literal', Location.zero),
          ).expect('identifier literal')
          : _identifierLiteralName;

  late final SqlGreenParser _identifierClausePart =
      flags.legacyIdentifierClauseOnly
          ? failure<ParseError, SqlGreen>(
            CustomError('identifier literal', Location.zero),
          ).expect('identifier literal')
          : _identifierLiteralNameWith(symbolToken(')'));

  /// An identifier in an identifier-lite position: a lambda parameter or a
  /// named-argument key. The `IDENTIFIER('...')` form must resolve to one
  /// part and is gated by [SqlParserFlags.legacyIdentifierClauseOnly].
  late final SqlGreenParser identifierNameParser =
      _identifierClauseParser |
      sqlNode(SqlSyn.identifierName, [singlePart(identifierToken())]) |
      _quotedName;

  /// The pinned `simpleIdentifier`: a simple strict identifier or a
  /// `strictNonReserved` word. The double-quoted alternative is gated.
  late final SqlGreenParser simpleIdentifierParser =
      sqlNode(SqlSyn.identifierName, [singlePart(identifierToken())]) |
      _quotedName;

  /// The pinned `strictIdentifier`, including the gated `IDENTIFIER('...')`
  /// alternative.
  late final SqlGreenParser strictIdentifierParser =
      strictIdentifierToken() | _quotedName | _identifierClauseParser;

  /// The pinned `simpleStrictIdentifier`, without `IDENTIFIER('...')`.
  late final SqlGreenParser simpleStrictIdentifierParser =
      strictIdentifierToken() | _quotedName;

  /// `?`.
  late final SqlGreenParser questionParameterMarker = sqlNode(
    SqlSyn.parameterMarker,
    [singlePart(symbolToken('?'))],
  );

  /// `:name`.
  late final SqlGreenParser namedParameterMarker = sqlNode(
    SqlSyn.namedParameterMarker,
    [singlePart(symbolToken(':')), singlePart(simpleIdentifierParser)],
  );

  /// The gated `parameterMarker`: `?` or `:name` when parameter substitution
  /// is enabled.
  late final SqlGreenParser parameterMarker =
      flags.parameterSubstitutionEnabled
          ? (namedParameterMarker | questionParameterMarker)
          : failure<ParseError, SqlGreen>(
            CustomError('parameter marker', Location.zero),
          ).expect('parameter marker');

  /// The ungated constant parameter forms.
  late final SqlGreenParser constantParameterMarker =
      namedParameterMarker | questionParameterMarker;

  /// One string literal or parameter marker, without coalescing.
  late final SqlGreenParser singleStringLit = sqlNode(SqlSyn.singleStringLit, [
    singlePart(singleStringLitWithoutMarker | parameterMarker),
  ]);

  /// The pinned `stringLit`: one or more `singleStringLit`.
  late final SqlGreenParser stringLitParser = sqlNode(SqlSyn.stringLiteral, [
    singlePart(singleStringLit),
    manyParts(singlePart(singleStringLit)),
  ]);

  /// The constant's string literal. A lone marker is the constant marker
  /// alternative; a string, or a marker adjacent to a string, is a string
  /// literal.
  late final SqlGreenParser _constantStringLiteral = stringLitParser.flatMap((
    green,
  ) {
    final hasString = _containsStringToken(green);
    final parts =
        _childrenOf(green)
            .where(
              (child) =>
                  child is GreenTree<SqlTok, SqlSyn> &&
                  child.kind == SqlSyn.singleStringLit,
            )
            .length;
    return !hasString && parts < 2
        ? failure<ParseError, SqlGreen>(
          CustomError('constant string literal', Location.zero),
        ).expect('constant string literal')
        : succeed<ParseError, SqlGreen>(green);
  });

  /// `INTEGER_VALUE | parameterMarker`.
  late final SqlGreenParser integerValue = sqlNode(SqlSyn.integerValue, [
    singlePart(_integerValueLiteral | parameterMarker),
  ]);

  late final SqlGreenParser _integerValueLiteral = numberToken().flatMap((
    green,
  ) {
    final text = significantText(green) ?? '';
    return RegExp(r'^[0-9]+$').hasMatch(text)
        ? succeed<ParseError, SqlGreen>(green)
        : failure<ParseError, SqlGreen>(
          CustomError('integer value', Location.zero),
        ).expect('integer value');
  });

  /// The pinned `constant` forms.
  late final SqlGreenParser constantParser =
      _constantStringLiteral |
      constantParameterMarker |
      _nullLiteral |
      _booleanLiteral |
      _intervalLiteral |
      _typedLiteral |
      _numberLiteral;

  SqlGreenParser _identifierLiteralNameWith(
    Parser<ParseError, GreenNode<SqlTok, SqlSyn>> close,
  ) => sqlNode(SqlSyn.identifierName, [
    singlePart(_keyword('identifier')),
    singlePart(symbolToken('(')),
    singlePart(stringToken()),
    singlePart(close),
  ]).flatMap((green) {
    final raw = _firstTokenText(green, SqlTok.string);
    return _validated(
      green,
      raw == null
          ? 'identifier name requires a literal'
          : validateSingleIdentifierLiteral(sqlStringValue(raw)),
    );
  });

  late final SqlGreenParser _identifierLiteralName = _identifierLiteralNameWith(
    expectToken(SqlTok.rparen, symbolToken(')')),
  );

  /// One part of a multipart name. The ordinary expression name allows the
  /// strict-non-reserved words (`left`, `right`, `inner`, ...), which Spark's
  /// `identifier` rule also admits.
  late final SqlGreenParser _qualifiedNamePart =
      _identifierClausePart |
      sqlNode(SqlSyn.identifierName, [singlePart(identifierToken())]) |
      _quotedName;

  /// One part of a relation name. Relation names are strict: the sixteen
  /// strict-non-reserved words are excluded.
  late final SqlGreenParser _strictQualifiedNamePart =
      _identifierClausePart |
      sqlNode(SqlSyn.identifierName, [singlePart(strictIdentifierToken())]) |
      _quotedName;

  /// `name => value`.
  late final SqlGreenParser _namedArgument = sqlNode(SqlSyn.namedArgument, [
    singlePart(identifierNameParser),
    singlePart(symbolToken('=>')),
    singlePart(defer<ParseError, SqlGreen>(() => expression)),
  ]);

  /// One function or table-function argument: a named table argument, a table
  /// argument, a named expression argument, or an expression.
  late final SqlGreenParser functionArgumentParser =
      _functionTableNamedArgument |
      _tableArgument |
      _namedArgument |
      defer<ParseError, SqlGreen>(() => expression);

  /// `key => TABLE(...)`, the pinned [functionTableNamedArgumentExpression].
  late final SqlGreenParser _functionTableNamedArgument =
      sqlNode(SqlSyn.namedArgument, [
        singlePart(identifierNameParser),
        singlePart(symbolToken('=>')),
        singlePart(_tableArgument),
      ]);

  /// `TABLE(table) [AS? alias] [partitioning]`.
  late final SqlGreenParser _tableArgument =
      sqlNode(SqlSyn.tableArgument, [
        singlePart(_keyword('table')),
        singlePart(symbolToken('(')),
        singlePart(defer<ParseError, SqlGreen>(_query)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        optionalPart(_tableArgumentAlias),
        optionalPart(_tableArgumentPartitioning),
      ]) |
      sqlNode(SqlSyn.tableArgument, [
        singlePart(_keyword('table')),
        singlePart(symbolToken('(')),
        singlePart(qualifiedNameParser),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        optionalPart(_tableArgumentAlias),
        optionalPart(_tableArgumentPartitioning),
      ]) |
      sqlNode(SqlSyn.tableArgument, [
        singlePart(_keyword('table')),
        singlePart(qualifiedNameParser),
        optionalPart(_tableArgumentAlias),
        optionalPart(_tableArgumentPartitioning),
      ]);

  /// `AS name` or a bare name that is not a partitioning clause word.
  late final SqlGreenParser _tableArgumentAlias =
      asAliasParser | _tableArgumentBareAlias;

  late final SqlGreenParser _tableArgumentBareAlias = aliasNameParser.flatMap((
    green,
  ) {
    final text = significantText(green)?.toLowerCase();
    if (text == 'with') {
      return failure<ParseError, SqlGreen>(
        CustomError('table argument alias', Location.zero),
      );
    }
    return succeed<ParseError, SqlGreen>(
      GreenTree<SqlTok, SqlSyn>(SqlSyn.alias, [green]),
    );
  });

  /// `WITH SINGLE PARTITION`, or partition and optional order by.
  late final SqlGreenParser _tableArgumentPartitioning =
      sqlNode(SqlSyn.tableArgumentPartitioning, [
        singlePart(_keyword('with')),
        singlePart(_keyword('single')),
        singlePart(_keyword('partition')),
      ]) |
      sqlNode(SqlSyn.tableArgumentPartitioning, [
        singlePart(_tableArgumentPartitionBy),
        optionalPart(_tableArgumentOrderBy),
      ]);

  late final SqlGreenParser _tableArgumentPartitionBy =
      sqlNode(SqlSyn.tableArgumentPartitionBy, [
        singlePart(_keyword('partition') | _keyword('distribute')),
        singlePart(_keyword('by')),
        singlePart(defer<ParseError, SqlGreen>(() => expression)),
        manyParts(
          pairParts(
            symbolToken(','),
            defer<ParseError, SqlGreen>(() => expression),
          ),
        ),
      ]);

  late final SqlGreenParser _tableArgumentOrderBy =
      sqlNode(SqlSyn.tableArgumentOrderBy, [
        singlePart(_keyword('order') | _keyword('sort')),
        singlePart(_keyword('by')),
        singlePart(defer<ParseError, SqlGreen>(() => sortKeyParser)),
        manyParts(
          pairParts(
            symbolToken(','),
            defer<ParseError, SqlGreen>(() => sortKeyParser),
          ),
        ),
      ]);

  /// `argument, argument, ...`
  late final SqlGreenListParser functionArgumentListParser = greenSeq([
    singlePart(functionArgumentParser),
    manyParts(pairParts(symbolToken(','), functionArgumentParser)),
  ]);

  late final SqlGreenParser _parenExpression =
      sqlNode(SqlSyn.scalarSubquery, [
        singlePart(symbolToken('(')),
        singlePart(
          defer<ParseError, SqlGreen>(_query).flatMap(
            (query) =>
                !_isCleanQuery(query)
                    ? failure<ParseError, SqlGreen>(
                      CustomError('subquery', Location.zero),
                    )
                    : succeed<ParseError, SqlGreen>(query),
          ),
        ),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      _rowConstructor |
      sqlNode(SqlSyn.parenExpr, [
        singlePart(symbolToken('(')),
        singlePart(starExpressionParser),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.parenExpr, [
        singlePart(symbolToken('(')),
        singlePart(defer(() => expression)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  /// `( item, item, ... )` with two or more items.
  ///
  /// The alternatives after the scalar-subquery branch are tried in this
  /// order: the row constructor needs at least one comma, so `(a)` falls
  /// through to the parenthesised expression. The lambda lookahead sits above
  /// this rule, so `(x, y) -> body` stays a lambda.
  late final SqlGreenParser _rowConstructor = sqlNode(SqlSyn.rowConstructor, [
    singlePart(symbolToken('(')),
    singlePart(namedExpressionParser),
    pairParts(symbolToken(','), namedExpressionParser),
    manyParts(pairParts(symbolToken(','), namedExpressionParser)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// The grammar's string-function special forms.
  ///
  /// These are tried before the ordinary function call. `TRIM(s)`,
  /// `POSITION(a, b)`, and `OVERLAY(a, b, c)` fail here and stay function
  /// calls; `SUBSTRING`/`SUBSTR` accept both `FROM` and comma separators.
  late final SqlGreenParser _specialFunction =
      _positionExpr | _substringExpr | _trimExpr | _overlayExpr;

  late final SqlGreenParser _positionExpr = sqlNode(SqlSyn.positionExpr, [
    singlePart(_keyword('position')),
    singlePart(symbolToken('(')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    singlePart(_keyword('in')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenParser _substringExpr = sqlNode(SqlSyn.substringExpr, [
    singlePart(_keyword('substring') | _keyword('substr')),
    singlePart(symbolToken('(')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    singlePart(_keyword('from') | symbolToken(',')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('for') | symbolToken(',')),
        singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
      ]),
    ),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenParser _trimExpr = sqlNode(SqlSyn.trimExpr, [
    singlePart(_keyword('trim')),
    singlePart(symbolToken('(')),
    optionalPart(_trimOption),
    optionalPart(_trimString),
    singlePart(_keyword('from')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenParser _trimOption =
      _keyword('both') | _keyword('leading') | _keyword('trailing');

  /// `trimStr` only when `FROM` does not follow.
  late final SqlGreenParser _trimString = _fromAhead.flatMap(
    (isFrom) =>
        isFrom
            ? failure<ParseError, SqlGreen>(
              CustomError('trim string', Location.zero),
            )
            : defer<ParseError, SqlGreen>(() => _comparison),
  );

  late final Parser<ParseError, bool> _fromAhead =
      (triviaRun.thenSkip(_keyword('from')).lookAhead.map((_) => true)) |
      succeed<ParseError, bool>(false);

  /// `STRUCT([argument, ...])`.
  late final SqlGreenParser _structExpr = sqlNode(SqlSyn.structExpr, [
    singlePart(_keyword('struct')),
    singlePart(symbolToken('(')),
    optionalListPart(_structArgumentList),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenListParser _structArgumentList = greenSeq([
    singlePart(_structArgument),
    manyParts(pairParts(symbolToken(','), _structArgument)),
  ]);

  /// One `STRUCT` argument: `*`/`qualifier.*` or a named expression.
  late final SqlGreenParser _structArgument =
      sqlNode(SqlSyn.structArgument, [singlePart(starExpressionParser)]) |
      sqlNode(SqlSyn.structArgument, [singlePart(namedExpressionParser)]);

  late final SqlGreenParser _overlayExpr = sqlNode(SqlSyn.overlayExpr, [
    singlePart(_keyword('overlay')),
    singlePart(symbolToken('(')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    singlePart(_keyword('placing')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    singlePart(_keyword('from')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('for')),
        singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
      ]),
    ),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `EXTRACT ( field FROM source )`.
  ///
  /// The field is an identifier: a bare word (every word keyword is an
  /// identifier in the default keyword mode) or a backticked name. The source
  /// is a value expression. The form is tried before the function call, so
  /// `extract(a, b)` and `extract('year', c)` stay calls.
  late final SqlGreenParser _extract = sqlNode(SqlSyn.extractExpr, [
    singlePart(_keyword('extract')),
    singlePart(symbolToken('(')),
    singlePart(identifierToken()),
    singlePart(_keyword('from')),
    singlePart(defer<ParseError, SqlGreen>(() => _comparison)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `IDENTIFIER(expression)` used as a function or table-function name.
  SqlGreenParser get identifierLiteNameParser => _identifierLiteName;

  /// `IDENTIFIER(expression)` used as a function name.
  late final SqlGreenParser _identifierLiteName =
      sqlNode(SqlSyn.identifierLiteName, [
        singlePart(_identifierLitePrefix),
        singlePart(symbolToken('(')),
        singlePart(defer<ParseError, SqlGreen>(() => expression)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  late final SqlGreenParser _identifierLitePrefix =
      _keyword('identifier') |
      identifierToken().flatMap((green) {
        final raw = significantText(green);
        if (raw == null) {
          return failure<ParseError, SqlGreen>(
            CustomError('identifier-lite prefix', Location.zero),
          );
        }
        final name =
            raw.length >= 2 && raw.startsWith('`') && raw.endsWith('`')
                ? raw.substring(1, raw.length - 1).replaceAll('``', '`')
                : raw;
        if (name.toUpperCase() != 'IDENTIFIER') {
          return failure<ParseError, SqlGreen>(
            CustomError('identifier-lite prefix', Location.zero),
          );
        }
        return succeed<ParseError, SqlGreen>(green);
      });

  /// `IDENTIFIER(expression)(arguments)`, the identifier-lite function call.
  late final SqlGreenParser _identifierLiteCall =
      sqlNode(SqlSyn.identifierLiteCall, [
        singlePart(_identifierLiteName),
        singlePart(symbolToken('(')),
        optionalPart(_functionArgs),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  late final SqlGreenParser _nameOrCall = qualifiedNameParser.flatMap(
    (name) => _callWith(name) | succeed<ParseError, SqlGreen>(name),
  );

  /// A dotted name: one or more identifier parts separated by `.`. A part is
  /// a bare or backticked identifier, or `IDENTIFIER('...')` with the
  /// single-part rule.
  late final SqlGreenParser qualifiedNameParser =
      sqlNode(SqlSyn.qualifiedName, [
        singlePart(_qualifiedNamePart),
        manyParts(pairParts(symbolToken('.'), _qualifiedNamePart)),
      ]);

  /// A relation name: a strict multipart identifier.
  late final SqlGreenParser strictQualifiedNameParser =
      sqlNode(SqlSyn.qualifiedName, [
        singlePart(_strictQualifiedNamePart),
        manyParts(pairParts(symbolToken('.'), _strictQualifiedNamePart)),
      ]);

  /// `multipartIdentifier (',' multipartIdentifier)*`.
  late final SqlGreenParser multipartIdentifierListParser =
      sqlNode(SqlSyn.multipartIdentifierList, [
        singlePart(qualifiedNameParser),
        manyParts(pairParts(symbolToken(','), qualifiedNameParser)),
      ]);

  SqlGreenParser _callWith(SqlGreen name) => sqlNode(SqlSyn.functionCall, [
    greenList(name),
    singlePart(symbolToken('(')),
    optionalPart(_keyword('distinct')),
    optionalPart(_functionArgs),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    optionalPart(withinGroupSuffixParser),
    optionalPart(filterSuffixParser),
    optionalPart(nullsSuffixParser),
    optionalPart(windowSpecParser),
  ]).flatMap((call) => _validated(call, _validateFunctionCall(call)));

  /// `CURRENT_DATE`, `CURRENT_TIMESTAMP`, `CURRENT_USER`, `USER`,
  /// `SESSION_USER`, `CURRENT_TIME`, or `CURRENT_PATH`.
  ///
  /// The node is the same `qualifiedName` the column-reference alternative
  /// builds, so the AST stays `SqlColumn(name)`. A following `(` leaves the
  /// name to the ordinary function-call alternative.
  late final SqlGreenParser _currentLike = _wordName(_currentLikeWords).flatMap(
    (green) => _parenFollows.flatMap(
      (open) =>
          open
              ? failure<ParseError, SqlGreen>(
                CustomError('current-like name', Location.zero),
              ).expect('current-like name')
              : succeed<ParseError, SqlGreen>(green),
    ),
  );

  late final Parser<ParseError, bool> _parenFollows =
      symbolToken('(').lookAhead.map((_) => true) | succeed(false);

  /// `TIMESTAMPADD|DATEADD|DATE_ADD|TIMESTAMPDIFF|DATEDIFF|DATE_DIFF|TIMEDIFF`
  /// `( datetimeUnit , valueExpression , valueExpression )`.
  ///
  /// The node is the same `SqlFunctionCall` the ordinary function call builds,
  /// so `TIMESTAMPADD(DAY, 1, ts)` keeps `SqlColumn(DAY)` as its first
  /// argument. A string unit stays rejected by the ordinary call validation,
  /// matching the builder's `invalidUnit` error.
  late final SqlGreenParser _datetimeUnitCall = sqlNode(SqlSyn.functionCall, [
    singlePart(_wordName(_datetimeUnitFunctions)),
    singlePart(symbolToken('(')),
    singlePart(
      sqlNode(SqlSyn.functionArgs, [
        singlePart(_wordName(_datetimeUnitWords)),
        singlePart(symbolToken(',')),
        singlePart(defer<ParseError, SqlGreen>(() => _additive)),
        singlePart(symbolToken(',')),
        singlePart(defer<ParseError, SqlGreen>(() => _additive)),
      ]),
    ),
    singlePart(symbolToken(')')),
    optionalPart(withinGroupSuffixParser),
    optionalPart(filterSuffixParser),
    optionalPart(nullsSuffixParser),
    optionalPart(windowSpecParser),
  ]);

  /// `FIRST|ANY_VALUE|LAST ( expression [IGNORE NULLS] )`, with the ordinary
  /// call suffixes after the close paren.
  ///
  /// The inner `IGNORE NULLS` is carried as the call's `nullsSuffix`, so
  /// `FIRST(x IGNORE NULLS)` lowers to `SqlFunctionCall(FIRST, [x], nulls:
  /// ignore)` and `FIRST(x)` keeps its old AST.
  late final SqlGreenParser _firstLastAnyValue = sqlNode(SqlSyn.functionCall, [
    singlePart(_wordName(_firstLastAnyValueNames)),
    singlePart(symbolToken('(')),
    optionalPart(
      sqlNode(SqlSyn.functionArgs, [
        singlePart(defer<ParseError, SqlGreen>(() => expression)),
      ]),
    ),
    optionalPart(_innerIgnoreNulls),
    singlePart(symbolToken(')')),
    optionalPart(withinGroupSuffixParser),
    optionalPart(filterSuffixParser),
    optionalPart(nullsSuffixParser),
    optionalPart(windowSpecParser),
  ]);

  late final SqlGreenParser _innerIgnoreNulls = sqlNode(SqlSyn.nullsSuffix, [
    singlePart(_keyword('ignore')),
    singlePart(_keyword('nulls')),
  ]);

  /// A validated bare word, wrapped as an `identifierName` inside a
  /// `qualifiedName` so it lowers to `SqlColumn` like the pinned name forms.
  SqlGreenParser _wordName(Set<String> words) => sqlNode(SqlSyn.qualifiedName, [
    singlePart(sqlNode(SqlSyn.identifierName, [singlePart(_wordToken(words))])),
  ]);

  SqlGreenParser _wordToken(Set<String> words) =>
      identifierToken().flatMap((green) {
        final text = significantText(green)?.toLowerCase();
        if (text == null || !words.contains(text)) {
          return failure<ParseError, SqlGreen>(
            CustomError('word', Location.zero),
          ).expect('word');
        }
        return succeed<ParseError, SqlGreen>(green);
      });

  /// `WITHIN GROUP (ORDER BY sortItem, ...)`.
  late final SqlGreenParser withinGroupSuffixParser =
      sqlNode(SqlSyn.withinGroupClause, [
        singlePart(_keyword('within')),
        singlePart(_keyword('group')),
        singlePart(symbolToken('(')),
        singlePart(_keyword('order')),
        singlePart(_keyword('by')),
        sortKeyListParser,
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  /// `IGNORE NULLS` or `RESPECT NULLS`.
  late final SqlGreenParser nullsSuffixParser = sqlNode(SqlSyn.nullsSuffix, [
    singlePart(_keyword('ignore') | _keyword('respect')),
    singlePart(_keyword('nulls')),
  ]);

  /// `FILTER (WHERE condition)`.
  late final SqlGreenParser filterSuffixParser = sqlNode(SqlSyn.filterClause, [
    singlePart(_keyword('filter')),
    singlePart(symbolToken('(')),
    singlePart(_keyword('where')),
    singlePart(defer(() => expression)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// A function argument list. A single argument `*` or `qualifier.*` keeps
  /// the call's star form; a star in a comma-separated list is one argument.
  late final SqlGreenParser _functionArgs = _argumentList.map(
    (children) => GreenTree<SqlTok, SqlSyn>(SqlSyn.functionArgs, children),
  );

  /// One argument in a comma-separated list: a `*`/`qualifier.*` star is a
  /// function argument because Spark's `expression` includes `star`.
  late final SqlGreenParser _functionArgumentOrStar =
      starExpressionParser | functionArgumentParser;

  late final SqlGreenListParser _argumentList = greenSeq([
    singlePart(_functionArgumentOrStar),
    manyParts(pairParts(symbolToken(','), recovering(_functionArgumentOrStar))),
  ]);

  /// `*` or `qualifier.*`, with an optional `EXCEPT (...)` clause.
  late final SqlGreenParser starExpressionParser =
      sqlNode(SqlSyn.starExpr, [
        singlePart(symbolToken('*')),
        optionalPart(exceptClauseParser),
      ]) |
      sqlNode(SqlSyn.starExpr, [
        singlePart(qualifiedNameParser),
        singlePart(symbolToken('.')),
        singlePart(symbolToken('*')),
        optionalPart(exceptClauseParser),
      ]);

  /// `EXCEPT (name, ...)` on a star.
  late final SqlGreenParser exceptClauseParser = sqlNode(SqlSyn.exceptClause, [
    singlePart(_keyword('except')),
    singlePart(symbolToken('(')),
    singlePart(qualifiedNameParser),
    manyParts(pairParts(symbolToken(','), qualifiedNameParser)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `OVER name`, `OVER (name)`, or `OVER (definition [frame])`.
  late final SqlGreenParser windowSpecParser = sqlNode(SqlSyn.windowSpec, [
    singlePart(_keyword('over')),
    singlePart(_windowSpecBody),
  ]);

  late final SqlGreenParser _windowSpecBody =
      _windowReference | _windowDefinition;

  late final SqlGreenParser _windowReference =
      sqlNode(SqlSyn.windowReference, [singlePart(_windowName)]) |
      _parenthesizedReference;

  /// `( name )`, recognized before a definition so the leading `(` is not
  /// committed to the definition branch.
  late final SqlGreenParser _parenthesizedReference =
      _parenthesizedReferenceAhead.flatMap(
        (_) => sqlNode(SqlSyn.windowReference, [
          singlePart(symbolToken('(')),
          singlePart(_windowName),
          singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        ]),
      );

  late final Parser<ParseError, SqlGreen> _parenthesizedReferenceAhead =
      symbolToken(
        '(',
      ).thenSkip(_windowName).thenSkip(symbolToken(')')).lookAhead;

  late final SqlGreenParser _windowDefinition =
      sqlNode(SqlSyn.windowDefinition, [
        singlePart(symbolToken('(')),
        _windowDefinitionBody,
        optionalPart(windowFrameParser),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  /// `CLUSTER BY ...`, or the optional `PARTITION BY` and `ORDER BY` pair.
  late final Parser<ParseError, List<SqlGreen>> _windowDefinitionBody =
      singlePart(_clusterByClause) |
      greenSeq([
        optionalPart(_windowPartitionClause),
        optionalPart(_windowOrderClause),
      ]);

  late final SqlGreenParser _clusterByClause =
      sqlNode(SqlSyn.windowPartitionBy, [
        singlePart(_keyword('cluster')),
        singlePart(_keyword('by')),
        expressionListParser,
      ]);

  late final SqlGreenParser _windowPartitionClause =
      sqlNode(SqlSyn.windowPartitionBy, [
        singlePart(_keyword('partition') | _keyword('distribute')),
        singlePart(_keyword('by')),
        expressionListParser,
      ]);

  late final SqlGreenParser _windowOrderClause = sqlNode(SqlSyn.windowOrderBy, [
    singlePart(_keyword('order') | _keyword('sort')),
    singlePart(_keyword('by')),
    sortKeyListParser,
  ]);

  /// `ROWS|RANGE bound`, or `ROWS|RANGE BETWEEN bound AND bound`.
  late final SqlGreenParser windowFrameParser =
      sqlNode(SqlSyn.windowFrame, [
        singlePart(_frameKind),
        singlePart(_keyword('between')),
        singlePart(_frameBound),
        singlePart(_keyword('and')),
        singlePart(_frameBound),
      ]) |
      sqlNode(SqlSyn.windowFrame, [
        singlePart(_frameKind),
        singlePart(_frameBound),
      ]);

  late final SqlGreenParser _frameKind = _keyword('rows') | _keyword('range');

  late final SqlGreenParser _frameBound =
      sqlNode(SqlSyn.frameBound, [
        singlePart(_keyword('unbounded')),
        singlePart(_keyword('preceding') | _keyword('following')),
      ]) |
      sqlNode(SqlSyn.frameBound, [
        singlePart(_keyword('current')),
        singlePart(_keyword('row')),
      ]) |
      sqlNode(SqlSyn.frameBound, [
        singlePart(defer(() => expression)),
        singlePart(_keyword('preceding') | _keyword('following')),
      ]).flatMap((green) => _validated(green, _validateFrameBound(green)));

  /// A window name: one identifier or `IDENTIFIER('...')`, single-part.
  late final SqlGreenParser _windowName =
      sqlNode(SqlSyn.windowName, [
        singlePart(_keyword('identifier')),
        singlePart(symbolToken('(')),
        singlePart(stringToken()),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]).flatMap((green) {
        final raw = _firstTokenText(green, SqlTok.string);
        return _validated(
          green,
          raw == null
              ? 'window name requires an identifier literal'
              : validateSingleIdentifierLiteral(sqlStringValue(raw)),
        );
      }) |
      sqlNode(SqlSyn.windowName, [singlePart(identifierToken())]);

  /// `WINDOW name AS spec, ...`
  late final SqlGreenParser windowClauseParser = sqlNode(SqlSyn.windowClause, [
    singlePart(_keyword('window')),
    singlePart(_namedWindow),
    manyParts(pairParts(symbolToken(','), _namedWindow)),
  ]).flatMap((green) => _validated(green, _validateWindowClause(green)));

  late final SqlGreenParser _namedWindow = sqlNode(SqlSyn.namedWindow, [
    singlePart(_windowName),
    singlePart(_keyword('as')),
    singlePart(_windowSpecBody),
  ]);

  /// `expr, expr, ...`
  late final SqlGreenListParser expressionListParser = greenSeq([
    singlePart(defer(() => expression)),
    manyParts(pairParts(symbolToken(','), defer(() => expression))),
  ]);

  /// `expr [ASC | DESC], ...`
  late final SqlGreenListParser sortKeyListParser = greenSeq([
    singlePart(sortKeyParser),
    manyParts(pairParts(symbolToken(','), sortKeyParser)),
  ]);

  /// `expr [ASC | DESC] [NULLS FIRST | LAST]`
  late final SqlGreenParser sortKeyParser = sqlNode(SqlSyn.sortItem, [
    singlePart(defer(() => expression)),
    optionalPart(_keyword('asc') | _keyword('desc')),
    optionalPart(
      sqlNode(SqlSyn.nullsOrdering, [
        singlePart(_keyword('nulls')),
        singlePart(_keyword('first') | _keyword('last')),
      ]),
    ),
  ]);

  /// An identifier that may serve as a bare alias.
  late final SqlGreenParser aliasNameParser = identifierToken().flatMap((
    green,
  ) {
    final text = significantText(green)?.toLowerCase();
    if (text == null || aliasStopWords.contains(text)) {
      return failure<ParseError, SqlGreen>(
        CustomError('alias name', Location.zero),
      );
    }
    return succeed<ParseError, SqlGreen>(green);
  });

  /// `AS name`, where the name may be a bare or backticked identifier or an
  /// `IDENTIFIER('...')` literal with the single-part rule.
  late final SqlGreenParser asAliasParser = sqlNode(SqlSyn.alias, [
    singlePart(_keyword('as')),
    singlePart(identifierNameParser),
  ]);

  /// A bare name that is not a clause keyword.
  late final SqlGreenParser bareAliasParser = sqlNode(SqlSyn.alias, [
    singlePart(aliasNameParser),
  ]);

  /// `AS name` or a bare name.
  late final SqlGreenParser aliasParser = asAliasParser | bareAliasParser;

  /// `expression [AS? alias]`.
  ///
  /// Used by row-constructor items and pivot aggregates. The alias stays in
  /// the green tree; a row constructor drops it from the AST.
  late final SqlGreenParser namedExpressionParser = sqlNode(
    SqlSyn.namedExpression,
    [singlePart(defer(() => expression)), optionalPart(aliasParser)],
  );

  // ---- Helpers ----

  SqlGreenParser _keyword(String word) => keywordToken(word);

  /// One keyword from [units], tried in order.
  SqlGreenParser _unitChoice(List<String> units) {
    SqlGreenParser? choice;
    for (final unit in units) {
      final branch = _keyword(unit);
      choice = choice == null ? branch : choice | branch;
    }
    return choice!;
  }

  /// One operator at one precedence level: every symbol in [symbols], tried
  /// longest first so a shorter symbol cannot split a longer one.
  Parser<ParseError, SqlBinaryFolder> _symbolOperator(List<String> symbols) {
    Parser<ParseError, SqlBinaryFolder>? choice;
    for (final symbol in symbols) {
      final branch = symbolToken(symbol).map<SqlBinaryFolder>(
        (operator) => (left, right) => _binaryNode(operator, left, right),
      );
      choice = choice == null ? branch : choice | branch;
    }
    return choice!;
  }

  /// A choice over literal symbols, tried in the given order.
  SqlGreenParser _symbolChoice(List<String> symbols) {
    SqlGreenParser? choice;
    for (final symbol in symbols) {
      final branch = symbolToken(symbol);
      choice = choice == null ? branch : choice | branch;
    }
    return choice!;
  }

  Parser<ParseError, SqlBinaryFolder> _keywordOperator(String word) =>
      _keyword(word).map<SqlBinaryFolder>(
        (operator) => (left, right) => _binaryNode(operator, left, right),
      );

  SqlGreenParser _foldLeft(
    SqlGreenParser operand,
    Parser<ParseError, SqlBinaryFolder> operator,
  ) => operand.chainl1(operator);

  /// Recover a failed element at a clause or list boundary.
  SqlGreenParser recovering(SqlGreenParser inner) =>
      inner.recover(recoveryParser);

  /// Skip to the next clause keyword or list separator and wrap the skipped
  /// text in a [GreenUnexpected].
  ///
  /// `syncUntil` can only stop at single characters; the boundaries in this
  /// grammar are clause keywords (`FROM`, `WHERE`, ...), so the stop test is
  /// a keyword lookahead. At a stop point the skip consumes nothing and the
  /// recovery is zero-width, which keeps the surrounding structure intact.
  late final SqlGreenParser recoveryParser = _skipToBoundary.capture.map(
    (skipped) =>
        skipped.isEmpty
            ? GreenUnexpected<SqlTok, SqlSyn>(const [])
            : GreenUnexpected<SqlTok, SqlSyn>([
              GreenToken<SqlTok, SqlSyn>(SqlTok.error, skipped),
            ]),
  );

  late final Parser<ParseError, void> _skipToBoundary =
      _atBoundary.notFollowedBy.skipThen(anyChar()).skipMany;

  late final Parser<ParseError, Object?> _atBoundary =
      choice<ParseError, Object?>([
        for (final word in _boundaryWords) _keyword(word).lookAhead,
        for (final symbol in const ['(', ')', ',', ';'])
          symbolToken(symbol).lookAhead,
      ]);

  static const List<String> _boundaryWords = [
    'from',
    'where',
    'group',
    'having',
    'order',
    'limit',
    'union',
    'intersect',
    'except',
    'when',
    'then',
    'else',
    'end',
  ];
}

GreenTree<SqlTok, SqlSyn> _binaryNode(
  SqlGreen operator,
  SqlGreen left,
  SqlGreen right,
) => GreenTree<SqlTok, SqlSyn>(SqlSyn.binaryExpr, [left, operator, right]);

/// Whether [green] contains no recovery markers.
///
/// A recovered query is not a valid subquery; the dispatch falls back to the
/// expression list or parenthesized expression.
bool _isCleanQuery(SqlGreen green) {
  final stack = <SqlGreen>[green];
  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    switch (node) {
      case GreenMissing<SqlTok, SqlSyn>():
      case GreenUnexpected<SqlTok, SqlSyn>():
        return false;
      case GreenTree<SqlTok, SqlSyn>(:final children):
        stack.addAll(children);
      case GreenToken<SqlTok, SqlSyn>():
        break;
    }
  }
  return true;
}

List<GreenNode<SqlTok, SqlSyn>> _childrenOf(SqlGreen green) =>
    green is GreenTree<SqlTok, SqlSyn> ? green.children : const [];

bool _containsParameterMarker(SqlGreen green) {
  if (green is GreenTree<SqlTok, SqlSyn>) {
    if (green.kind == SqlSyn.parameterMarker ||
        green.kind == SqlSyn.namedParameterMarker) {
      return true;
    }
    return green.children.any(_containsParameterMarker);
  }
  return false;
}

bool _containsStringToken(SqlGreen green) {
  final token = significantToken(green);
  if (token != null && token.kind == SqlTok.string) return true;
  if (green is GreenTree<SqlTok, SqlSyn>) {
    return green.children.any(_containsStringToken);
  }
  return false;
}

bool _hasAdjacentStringLiteral(SqlGreen green) {
  if (green is GreenTree<SqlTok, SqlSyn>) {
    if (green.kind == SqlSyn.stringLiteral) {
      var count = 0;
      void countStrings(SqlGreen node) {
        final token = significantToken(node);
        if (token != null && token.kind == SqlTok.string) {
          count++;
          return;
        }
        if (node is GreenTree<SqlTok, SqlSyn>) {
          for (final child in node.children) {
            countStrings(child);
          }
        }
      }

      countStrings(green);
      if (count > 1) return true;
    }
    return green.children.any(_hasAdjacentStringLiteral);
  }
  return false;
}

/// Wraps [green] in a located failure when [reason] is not null.
Parser<ParseError, SqlGreen> _validated(SqlGreen green, Reason reason) {
  if (reason == null) return succeed<ParseError, SqlGreen>(green);
  return failure<ParseError, SqlGreen>(
    CustomError(reason, Location.zero),
  ).expect(reason);
}

const Set<String> _datetimeUnitFunctions = {
  'timestampadd',
  'dateadd',
  'date_add',
  'timestampdiff',
  'datediff',
  'date_diff',
  'timediff',
};

/// The pinned `currentLike` names.
const Set<String> _currentLikeWords = {
  'current_date',
  'current_timestamp',
  'current_user',
  'user',
  'session_user',
  'current_time',
  'current_path',
};

/// The pinned `datetimeUnit` units.
const Set<String> _datetimeUnitWords = {
  'year',
  'quarter',
  'month',
  'week',
  'day',
  'dayofyear',
  'hour',
  'minute',
  'second',
  'millisecond',
  'microsecond',
};

/// The pinned `first`, `any_value`, and `last` alternatives.
const Set<String> _firstLastAnyValueNames = {'first', 'any_value', 'last'};

const Set<SqlSyn> _boundLiteralKinds = {
  SqlSyn.numberLiteral,
  SqlSyn.stringLiteral,
  SqlSyn.nullLiteral,
  SqlSyn.booleanLiteral,
  SqlSyn.typedLiteral,
  SqlSyn.intervalLiteral,
};

const Set<SqlSyn> _expressionSyntaxKinds = {
  SqlSyn.numberLiteral,
  SqlSyn.stringLiteral,
  SqlSyn.nullLiteral,
  SqlSyn.booleanLiteral,
  SqlSyn.typedLiteral,
  SqlSyn.intervalLiteral,
  SqlSyn.qualifiedName,
  SqlSyn.starExpr,
  SqlSyn.parenExpr,
  SqlSyn.unaryExpr,
  SqlSyn.binaryExpr,
  SqlSyn.isNullExpr,
  SqlSyn.betweenExpr,
  SqlSyn.inExpr,
  SqlSyn.likeExpr,
  SqlSyn.existsExpr,
  SqlSyn.inSubquery,
  SqlSyn.scalarSubquery,
  SqlSyn.caseExpr,
  SqlSyn.castExpr,
  SqlSyn.trimExpr,
  SqlSyn.substringExpr,
  SqlSyn.overlayExpr,
  SqlSyn.positionExpr,
  SqlSyn.structExpr,
  SqlSyn.tableArgument,
  SqlSyn.collateExpr,
  SqlSyn.functionCall,
};

String? _validateFrameBound(SqlGreen bound) {
  for (final child in _childrenOf(bound)) {
    if (child is! GreenTree<SqlTok, SqlSyn>) continue;
    if (!_expressionSyntaxKinds.contains(child.kind)) continue;
    return _isLiteralBound(child) ? null : 'frame bound must be a literal';
  }
  return null;
}

bool _isLiteralBound(SqlGreen node) {
  if (node is! GreenTree<SqlTok, SqlSyn>) return false;
  if (_boundLiteralKinds.contains(node.kind)) return true;
  if (node.kind != SqlSyn.parenExpr &&
      node.kind != SqlSyn.unaryExpr &&
      node.kind != SqlSyn.binaryExpr &&
      node.kind != SqlSyn.castExpr) {
    return false;
  }
  final expressions = [
    for (final child in node.children)
      if (child is GreenTree<SqlTok, SqlSyn> &&
          _expressionSyntaxKinds.contains(child.kind))
        child,
  ];
  return expressions.isNotEmpty && expressions.every(_isLiteralBound);
}

String? _firstTokenText(SqlGreen node, SqlTok kind) {
  for (final child in _childrenOf(node)) {
    final token = significantToken(child);
    if (token != null && token.kind == kind) return token.text;
  }
  return null;
}

String _decodeName(String raw) {
  if (raw.length >= 2 && raw.startsWith('`') && raw.endsWith('`')) {
    return raw.substring(1, raw.length - 1).replaceAll('``', '`');
  }
  return raw;
}

String _windowNameText(SqlGreen node) {
  for (final child in _childrenOf(node)) {
    final token = significantToken(child);
    if (token == null) continue;
    if (token.kind == SqlTok.identifier) return _decodeName(token.text);
    if (token.kind == SqlTok.string) {
      return _decodeName(sqlStringValue(token.text));
    }
  }
  return '';
}

SqlGreen? _childOfKind(SqlGreen node, Set<SqlSyn> kinds) {
  for (final child in _childrenOf(node)) {
    if (child is GreenTree<SqlTok, SqlSyn> && kinds.contains(child.kind)) {
      return child;
    }
  }
  return null;
}

String? _validateWindowClause(SqlGreen clause) {
  final named = <SqlGreen>[];
  for (final child in _childrenOf(clause)) {
    if (child is GreenTree<SqlTok, SqlSyn> &&
        child.kind == SqlSyn.namedWindow) {
      named.add(child);
    }
  }
  final names = <String>[];
  final targets = <String, String?>{};
  for (final entry in named) {
    final nameNode = _childOfKind(entry, {SqlSyn.windowName});
    if (nameNode == null) continue;
    final name = _windowNameText(nameNode);
    names.add(name);
    final spec = _childOfKind(entry, {
      SqlSyn.windowReference,
      SqlSyn.windowDefinition,
    });
    String? target;
    if (spec != null &&
        spec is GreenTree<SqlTok, SqlSyn> &&
        spec.kind == SqlSyn.windowReference) {
      final targetNode = _childOfKind(spec, {SqlSyn.windowName});
      target = targetNode == null ? '' : _windowNameText(targetNode);
    }
    targets[name] = target;
  }
  if (names.toSet().length != names.length) {
    return 'duplicate window definition';
  }
  for (final target in targets.values) {
    if (target == null) continue;
    if (!targets.containsKey(target)) {
      return 'window reference "$target" is not defined';
    }
    if (targets[target] != null) {
      return 'a window reference cannot refer to another reference';
    }
  }
  return null;
}

String? _validateFunctionCall(SqlGreen call) {
  if (call is! GreenTree<SqlTok, SqlSyn>) return null;
  final children = call.children;
  if (children.isEmpty) return null;
  final name = _nameText(children.first).toLowerCase();
  final args = _directChild(call, SqlSyn.functionArgs);
  final expressions =
      args == null
          ? const <SqlGreen>[]
          : [
            for (final child in args.children)
              if (child is GreenTree<SqlTok, SqlSyn> &&
                  child.kind != SqlSyn.token)
                child,
          ];
  if (name == 'identifier') {
    // Only the identifier-lite form is checked here. A suffix makes this an
    // ordinary function call, as in AstBuilder.visitFunctionCall.
    if (children.any((child) => isKeyword(child, 'distinct')) ||
        _directChild(call, SqlSyn.filterClause) != null ||
        _directChild(call, SqlSyn.windowSpec) != null) {
      return null;
    }
    if (expressions.length != 1) return null;
    final expression = expressions.single;
    if (expression is GreenTree<SqlTok, SqlSyn> &&
        expression.kind == SqlSyn.scalarSubquery) {
      return _countKind(expression, SqlSyn.selectItem) > 1
          ? 'IDENTIFIER does not accept a multi-column subquery'
          : null;
    }
    final literal = _stringLiteralText(expression);
    if (literal != null) {
      return validateIdentifierLiteral(sqlStringValue(literal));
    }
    return null;
  }
  if (_datetimeUnitFunctions.contains(name) &&
      expressions.length >= 3 &&
      _stringLiteralText(expressions.first) != null) {
    return 'datetime unit must be a keyword, not a string';
  }
  return null;
}

GreenTree<SqlTok, SqlSyn>? _directChild(SqlGreen node, SqlSyn kind) {
  if (node is! GreenTree<SqlTok, SqlSyn>) return null;
  for (final child in node.children) {
    if (child is GreenTree<SqlTok, SqlSyn> && child.kind == kind) return child;
  }
  return null;
}

String _nameText(SqlGreen green) {
  final parts = <String>[];
  void walk(SqlGreen node) {
    if (node is GreenToken<SqlTok, SqlSyn>) {
      if (node.kind == SqlTok.identifier || node.kind == SqlTok.keyword) {
        parts.add(node.text);
      }
    } else if (node is GreenTree<SqlTok, SqlSyn>) {
      for (final child in node.children) {
        walk(child);
      }
    }
  }

  walk(green);
  return parts.join('.');
}

int _countKind(SqlGreen node, SqlSyn kind) {
  var count = 0;
  void walk(SqlGreen current) {
    if (current is GreenTree<SqlTok, SqlSyn>) {
      if (current.kind == kind) count++;
      for (final child in current.children) {
        walk(child);
      }
    }
  }

  walk(node);
  return count;
}

String? _stringLiteralText(SqlGreen node) {
  if (node is! GreenTree<SqlTok, SqlSyn> || node.kind != SqlSyn.stringLiteral) {
    return null;
  }
  final raws = <String>[];
  void walk(SqlGreen green) {
    final token = significantToken(green);
    if (token != null && token.kind == SqlTok.string) {
      raws.add(token.text);
      return;
    }
    if (green is GreenTree<SqlTok, SqlSyn>) {
      for (final child in green.children) {
        walk(child);
      }
    }
  }

  walk(node);
  return raws.isEmpty ? null : raws.join();
}

/// Strips the `UTC` or `GMT` label from a numeric zone offset so the shared
/// timestamp validator sees the equivalent bare offset.
///
/// Spark's formatter accepts `UTC+08:00`, `UTC+080000`, and the `GMT` forms as
/// well as the bare offsets; `validateTimestampLiteral` already accepts the
/// bare forms.
String _normalizeTimestampZone(String value) => value.replaceFirst(
  RegExp(r'(UTC|GMT)(?=[+-]\d)', caseSensitive: false),
  '',
);
