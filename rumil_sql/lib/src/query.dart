/// Query grammar for the Spark SQL subset.
///
/// One query per input, with the clause set in `SPIKE.md`:
///
/// ```text
/// query    := queryBody [ORDER BY orderItem (',' orderItem)*]
///               [LIMIT (ALL | expr)]
/// queryBody:= queryPrimary
///           | queryBody (UNION | EXCEPT | MINUS) [ALL | DISTINCT] queryBody
///           | queryBody INTERSECT [ALL | DISTINCT] queryBody
/// queryPrimary := SELECT [ALL | DISTINCT] item (',' item)* [FROM relation]
///                    [WHERE expr] [GROUP BY expr (',' expr)*] [HAVING expr]
///               | TABLE name
///               | VALUES expression (',' expression)* [tableAlias]
///               | '(' query ')'
/// item     := '*' | qualifiedName '.' '*' | expr [[AS] alias]
/// relation := qualifiedName [[AS] alias] | '(' query ')' [[AS] alias]
/// ```
///
/// `INTERSECT` binds tighter than `UNION`/`EXCEPT`; the lower level is
/// left-associative. The legacy precedence configuration is out of scope.
///
/// Recovery has two boundaries. A select item or function argument that
/// fails is skipped to the next `,` `)` `;` or clause keyword and wrapped in
/// a [GreenUnexpected] (see `SqlExpressions.recoveryParser`). Anything left
/// after the statement, including a `;`, is skipped to end of input and
/// reported the same way, so a `Partial` parse always reproduces its input
/// exactly.
library;

import 'package:rumil/rumil.dart';

import 'ast.dart';
import 'analyze.dart';
import 'cache.dart';
import 'comment.dart';
import 'ddl.dart';
import 'declare.dart';
import 'dml.dart';
import 'execute.dart';
import 'explain.dart';
import 'expression.dart';
import 'extra.dart';
import 'lexer.dart';
import 'lower.dart';
import 'metadata.dart';
import 'params.dart';
import 'refresh.dart';
import 'relation_clauses.dart';
import 'repair.dart';
import 'reset.dart';
import 'set.dart';
import 'tokens.dart';
import 'truncate.dart';
import 'use.dart';
import 'validation.dart';

/// The statement-level grammar for one dialect.
///
/// Build once per dialect and reuse: constructing the parsers allocates the
/// whole grammar, and the parsers are immutable after construction.
final class SqlGrammar {
  /// Builds the grammar for [dialect] with [flags].
  SqlGrammar(this.dialect, {this.flags = const SqlParserFlags()}) {
    expressions = SqlExpressions(dialect, () => query, flags: flags);
  }

  /// The dialect this grammar was built for. No rule diverges between
  /// [SqlDialect.spark] and [SqlDialect.databricks] in this increment.
  final SqlDialect dialect;

  /// The parser configuration flags.
  final SqlParserFlags flags;

  /// The expression grammar used by this statement grammar.
  late final SqlExpressions expressions;

  /// The DDL statement subset.
  late final SqlDdlGrammar ddl = SqlDdlGrammar(this);

  /// The extra statement subset.
  late final SqlExtraGrammar extra = SqlExtraGrammar(this);

  /// The DML statement subset.
  late final SqlDmlGrammar dml = SqlDmlGrammar(this);

  /// The `DESCRIBE`/`DESC` and `SHOW` statement subset.
  late final SqlMetadataGrammar metadata = SqlMetadataGrammar(this);

  /// The `SET` statement subset.
  late final SqlSetGrammar set = SqlSetGrammar(this);

  /// The `DECLARE` variable subset.
  late final SqlDeclareGrammar declare = SqlDeclareGrammar(this);

  /// The `USE` subset.
  late final SqlUseGrammar use = SqlUseGrammar(this);

  /// The `EXPLAIN` subset.
  late final SqlExplainGrammar explain = SqlExplainGrammar(this);

  /// The `TRUNCATE TABLE` subset.
  late final SqlTruncateGrammar truncate = SqlTruncateGrammar(this);

  /// The `RESET` subset.
  late final SqlResetGrammar reset = SqlResetGrammar(this);

  /// The `ANALYZE TABLE` subset.
  late final SqlAnalyzeGrammar analyze = SqlAnalyzeGrammar(this);

  /// The `COMMENT ON` subset.
  late final SqlCommentGrammar comment = SqlCommentGrammar(this);

  /// The `REFRESH` subset.
  late final SqlRefreshGrammar refresh = SqlRefreshGrammar(this);

  /// The `CACHE`/`UNCACHE`/`CLEAR CACHE` subset.
  late final SqlCacheGrammar cache = SqlCacheGrammar(this);

  /// The `MSCK REPAIR TABLE` and `REPAIR TABLE` subset.
  late final SqlRepairGrammar repair = SqlRepairGrammar(this);

  /// The `EXECUTE IMMEDIATE` subset.
  late final SqlExecuteImmediateGrammar execute = SqlExecuteImmediateGrammar(
    this,
  );

  /// The relation clauses used by a `FROM` relation.
  late final SqlRelationClausesGrammar relationClauses =
      SqlRelationClausesGrammar(this);

  /// One statement, without the document terminator.
  ///
  /// The `EXPLAIN` alternative wraps this same parser, so a nested `EXPLAIN`
  /// parses; the reference is deferred to break the construction cycle.
  late final SqlGreenParser statement =
      ddl.statement |
      dml.statement |
      query |
      metadata.statement |
      set.statement |
      declare.statement |
      use.statement |
      truncate.statement |
      reset.statement |
      analyze.statement |
      comment.statement |
      refresh.statement |
      cache.statement |
      repair.statement |
      extra.statement |
      execute.statement |
      defer<ParseError, SqlGreen>(() => explain.statement);

  /// One statement and the trailing input, if any.
  late final SqlGreenParser document = sqlNode(SqlSyn.document, [
    singlePart(statement),
    optionalPart(symbolToken(';')),
    singlePart(
      syncUntil<SqlTok, SqlSyn>(eofToken(), const <String>{}, SqlTok.error),
    ),
  ]);

  /// A query: an optional CTE prefix, a query body, and the query-level
  /// organization.
  late final SqlGreenParser query = sqlNode(SqlSyn.query, [
    optionalPart(ctes),
    singlePart(queryBody),
    singlePart(queryOrganization),
  ]);

  /// `WITH name [(columns)] AS? (query), ...`
  ///
  /// Recursive CTEs are rejected rather than half-parsed.
  late final SqlGreenParser ctes = sqlNode(SqlSyn.ctes, [
    singlePart(_keyword('with')),
    optionalPart(_keyword('recursive')),
    singlePart(_namedQuery),
    manyParts(pairParts(symbolToken(','), _namedQuery)),
  ]).flatMap((green) => _validated(green, _validateCtes(green)));

  /// `name [(columns)] [MAX RECURSION LEVEL n] AS? (query)`
  late final SqlGreenParser _namedQuery = sqlNode(SqlSyn.namedQuery, [
    singlePart(expressions.identifierNameParser),
    optionalPart(columnList),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('max')),
        singlePart(_keyword('recursion')),
        singlePart(_keyword('level')),
        singlePart(numberToken()),
      ]),
    ),
    optionalPart(_keyword('as')),
    singlePart(symbolToken('(')),
    singlePart(defer<ParseError, SqlGreen>(() => query)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// The query body: set operations and pipe operators over query primaries.
  ///
  /// `INTERSECT` is handled by [_intersectTerm] (tightest). The outer loop
  /// handles an `INTERSECT` after a pipe, the left-associative
  /// `UNION`/`EXCEPT`/`MINUS` level, and the loosest pipe level. A pipe right
  /// side is a fixed operator, not a query term, so `A |> SELECT x UNION B`
  /// is a union of the pipe result.
  late final SqlGreenParser queryBody =
      flags.legacySetopsPrecedenceEnabled
          ? _legacyQueryBody
          : _defaultQueryBody;

  late final SqlGreenParser _defaultQueryBody = _intersectTerm.flatMap(
    (first) => _queryTermTail.many.map((tails) {
      var node = first;
      for (final tail in tails) {
        node = tail(node);
      }
      return node;
    }),
  );

  /// The legacy configuration puts all set operators on one level. Pipes and
  /// set operators interleave at that level, and each tail is left-associated.
  late final SqlGreenParser _legacyQueryBody = queryPrimary.flatMap(
    (first) => (_legacySetOpTail | _pipeTail).many.map((tails) {
      var node = first;
      for (final tail in tails) {
        node = tail(node);
      }
      return node;
    }),
  );

  late final Parser<ParseError, SqlGreen Function(SqlGreen)> _legacySetOpTail =
      _setOperator('intersect', 'union', 'except', 'minus')
          .zip(_setQuantifier.optional)
          .flatMap(
            (pair) => queryPrimary.map(
              (rhs) =>
                  (SqlGreen left) => GreenTree<SqlTok, SqlSyn>(
                    SqlSyn.setOperation,
                    [left, pair.$1, if (pair.$2 != null) pair.$2!, rhs],
                  ),
            ),
          );

  late final Parser<ParseError, SqlGreen Function(SqlGreen)> _queryTermTail =
      _intersectTail | _unionTail | _pipeTail;

  /// `INTERSECT` binds tighter than `UNION`, `EXCEPT`, and pipe.
  late final SqlGreenParser _intersectTerm = _setOpChain(queryPrimary, const [
    'intersect',
  ], queryPrimary);

  late final Parser<ParseError, SqlGreen Function(SqlGreen)> _intersectTail =
      _setOperator('intersect')
          .zip(_setQuantifier.optional)
          .flatMap(
            (pair) => _intersectTerm.map(
              (rhs) =>
                  (SqlGreen left) => GreenTree<SqlTok, SqlSyn>(
                    SqlSyn.setOperation,
                    [left, pair.$1, if (pair.$2 != null) pair.$2!, rhs],
                  ),
            ),
          );

  late final Parser<ParseError, SqlGreen Function(SqlGreen)> _unionTail =
      _setOperator('union', 'except', 'minus')
          .zip(_setQuantifier.optional)
          .flatMap(
            (pair) => _intersectTerm.map(
              (rhs) =>
                  (SqlGreen left) => GreenTree<SqlTok, SqlSyn>(
                    SqlSyn.setOperation,
                    [left, pair.$1, if (pair.$2 != null) pair.$2!, rhs],
                  ),
            ),
          );

  SqlGreenParser _setOperator(
    String first, [
    String? second,
    String? third,
    String? fourth,
  ]) {
    var choice = _keyword(first);
    if (second != null) choice = choice | _keyword(second);
    if (third != null) choice = choice | _keyword(third);
    if (fourth != null) choice = choice | _keyword(fourth);
    return choice;
  }

  /// The loosest pipe level.
  late final Parser<ParseError, SqlGreen Function(SqlGreen)> _pipeTail =
      _pipeOperator.flatMap(
        (pipeToken) => _pipeRightSide.map(
          (right) => (SqlGreen left) => _pipeNode(left, pipeToken, right),
        ),
      );

  late final SqlGreenParser _pipeOperator =
      symbolToken('|>') |
      symbolToken('|').flatMap(
        (token) => expressions.pipeStartAhead.flatMap(
          (isPipeStart) =>
              isPipeStart
                  ? succeed<ParseError, SqlGreen>(token)
                  : failure<ParseError, SqlGreen>(
                    CustomError('pipe operator', Location.zero),
                  ),
        ),
      );

  late final SqlGreenParser _pipeRightSide =
      _pipeSelectRight |
      _pipeExtendRight |
      _pipeSetRight |
      _pipeDropRight |
      _pipeAliasRight |
      whereClause |
      sample |
      joinRelation |
      _pipePivotRight |
      _pipeUnpivotRight |
      _pipeSetOperationRight |
      _pipeOrganizationRight |
      _pipeAggregateRight;

  /// `|> PIVOT (...)`, with the other clause rejected if it follows.
  late final SqlGreenParser _pipePivotRight = pivotClause.flatMap(
    (green) => _rejectSiblingClause(
      green,
      'a pipe allows one PIVOT or UNPIVOT clause',
    ),
  );

  /// `|> UNPIVOT (...)`, with the other clause rejected if it follows.
  late final SqlGreenParser _pipeUnpivotRight = unpivotClause.flatMap(
    (green) => _rejectSiblingClause(
      green,
      'a pipe allows one PIVOT or UNPIVOT clause',
    ),
  );

  /// Reject a clause when another `PIVOT (` or `UNPIVOT (` immediately
  /// follows in the same pipe.
  SqlGreenParser _rejectSiblingClause(SqlGreen green, String reason) =>
      _pivotClauseAhead.flatMap(
        (present) =>
            present
                ? failure<ParseError, SqlGreen>(
                  CustomError(reason, Location.zero),
                ).expect(reason)
                : succeed<ParseError, SqlGreen>(green),
      );

  SqlGreen _pipeNode(SqlGreen left, SqlGreen pipeToken, SqlGreen right) {
    if (right is GreenTree<SqlTok, SqlSyn> &&
        right.kind == SqlSyn.pipeSetOperation) {
      return GreenTree<SqlTok, SqlSyn>(SqlSyn.pipeSetOperation, [
        left,
        pipeToken,
        ...right.children,
      ]);
    }
    return GreenTree<SqlTok, SqlSyn>(SqlSyn.pipe, [left, pipeToken, right]);
  }

  /// `SELECT ... [GROUP BY ...] [WINDOW ...]`; no FROM or HAVING.
  ///
  /// Spark's parser accepts repeated WINDOW clauses in the pipe SELECT right
  /// side even though the builder rejects the second one at analysis. The
  /// repeated clauses are parsed and lowered in source order.
  late final SqlGreenParser _pipeSelectRight = sqlNode(SqlSyn.pipeSelect, [
    singlePart(selectClause),
    optionalPart(groupByClause),
    manyParts(singlePart(expressions.windowClauseParser)),
  ]);

  /// `EXTEND namedExpressionSeq`.
  late final SqlGreenParser _pipeExtendRight = sqlNode(SqlSyn.pipeExtend, [
    singlePart(_keyword('extend')),
    selectItems,
  ]);

  /// `SET name = expr, ...`.
  late final SqlGreenParser _pipeSetRight = sqlNode(SqlSyn.pipeSet, [
    singlePart(_keyword('set')),
    _pipeAssignments,
  ]);

  late final SqlGreenListParser _pipeAssignments = greenSeq([
    singlePart(_pipeAssignment),
    manyParts(pairParts(symbolToken(','), _pipeAssignment)),
  ]);

  late final SqlGreenParser _pipeAssignment = sqlNode(SqlSyn.pipeAssignment, [
    singlePart(expressions.qualifiedNameParser),
    singlePart(symbolToken('=')),
    singlePart(expressions.expression),
  ]).flatMap((green) {
    final name = _firstGreenOfKind(_greenChildren(green), SqlSyn.qualifiedName);
    final parts = name == null ? 0 : _identifierCount(name);
    return _validated(
      green,
      parts == 1 ? null : 'pipe SET requires a single-part key',
    );
  });

  /// `DROP name, ...`.
  late final SqlGreenParser _pipeDropRight = sqlNode(SqlSyn.pipeDrop, [
    singlePart(_keyword('drop')),
    singlePart(_pipeNameList),
  ]);

  late final SqlGreenParser _pipeNameList =
      expressions.multipartIdentifierListParser;

  /// `AS identifier` or `AS IDENTIFIER('literal')`.
  late final SqlGreenParser _pipeAliasRight = sqlNode(SqlSyn.pipeAlias, [
    singlePart(_keyword('as')),
    singlePart(_pipeAliasName),
  ]).flatMap((green) => _validated(green, _validatePipeAlias(green)));

  String? _validatePipeAlias(SqlGreen green) {
    final nested = _firstGreenOfKind(_greenChildren(green), SqlSyn.pipeAlias);
    if (nested == null) return null;
    final text = firstTextOfKind(_greenChildren(nested), SqlTok.string);
    if (text == null) return null;
    return validateSingleIdentifierLiteral(decodeStringLiteral(text));
  }

  late final SqlGreenParser _pipeAliasName =
      sqlNode(SqlSyn.pipeAlias, [
        singlePart(_keyword('identifier')),
        singlePart(symbolToken('(')),
        singlePart(stringToken()),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      identifierToken();

  /// `UNION|EXCEPT|MINUS|INTERSECT [ALL|DISTINCT] queryPrimary`.
  late final SqlGreenParser _pipeSetOperationRight =
      sqlNode(SqlSyn.pipeSetOperation, [
        singlePart(
          _setOperator('union', 'except', 'minus') | _keyword('intersect'),
        ),
        optionalPart(_setQuantifier),
        singlePart(defer<ParseError, SqlGreen>(() => queryPrimary)),
      ]);

  /// `ORDER BY ...`, `LIMIT ...`, `LIMIT ... OFFSET ...`, or `OFFSET ...`.
  ///
  /// A pipe allows exactly one result clause: ORDER BY alone, LIMIT alone,
  /// LIMIT with OFFSET, or OFFSET alone. ORDER BY combined with LIMIT or
  /// OFFSET stays out of scope and rejects rather than dropping the second
  /// clause.
  late final SqlGreenParser _pipeOrganizationRight = queryOrganization.flatMap((
    green,
  ) {
    final children = _greenChildren(green);
    bool has(SqlSyn kind) => children.any((child) => _greenKind(child) == kind);
    final hasGroup =
        has(SqlSyn.orderByClause) ||
        has(SqlSyn.clusterByClause) ||
        has(SqlSyn.distributeByClause) ||
        has(SqlSyn.sortByClause);
    final hasLimit = has(SqlSyn.limitClause);
    final hasOffset = has(SqlSyn.offsetClause);
    if (!hasGroup && !hasLimit && !hasOffset) {
      return failure<ParseError, SqlGreen>(
        CustomError('pipe organization', Location.zero),
      ).expect(
        'pipe organization requires ORDER BY, CLUSTER BY, DISTRIBUTE BY, '
        'SORT BY, LIMIT, or OFFSET',
      );
    }
    if (hasGroup && (hasLimit || hasOffset)) {
      return failure<ParseError, SqlGreen>(
        CustomError('pipe organization', Location.zero),
      ).expect('a pipe allows one result clause');
    }
    return succeed<ParseError, SqlGreen>(green);
  });

  /// `AGGREGATE namedExpressionSeq? [GROUP BY namedExpression, ...]?`.
  late final SqlGreenParser _pipeAggregateRight = (sqlNode(
            SqlSyn.pipeAggregate,
            [
              singlePart(_keyword('aggregate')),
              singlePart(_pipeAggregateGroupBy),
            ],
          ) |
          sqlNode(SqlSyn.pipeAggregate, [
            singlePart(_keyword('aggregate')),
            selectItems,
            optionalPart(_pipeAggregateGroupBy),
          ]) |
          sqlNode(SqlSyn.pipeAggregate, [singlePart(_keyword('aggregate'))]))
      .flatMap((green) => _validated(green, _validatePipeAggregate(green)));

  late final SqlGreenParser _pipeAggregateGroupBy = _groupByClauseParser(
    aliases: true,
  );

  String? _validatePipeAggregate(SqlGreen green) {
    final children = _greenChildren(green);
    final groupBy =
        children
            .where((child) => _greenKind(child) == SqlSyn.groupByClause)
            .toList();
    final items =
        children
            .where((child) => _greenKind(child) == SqlSyn.selectItem)
            .toList();
    if (groupBy.isEmpty && items.isEmpty) {
      return 'AGGREGATE requires expressions or grouping';
    }
    final text = GreenNodeOps.toSource(green);
    if (RegExp(r'\bover\s*\(', caseSensitive: false).hasMatch(text)) {
      return 'window functions are not allowed in AGGREGATE';
    }
    final groupByNode = groupBy.isEmpty ? null : groupBy.first;
    if (groupByNode != null &&
        _hasGroupingAnalytics(lowerGroupingClause(groupByNode, dialect))) {
      return 'grouping analytics are not allowed in AGGREGATE';
    }
    if (RegExp(
      r'\b(grouping|grouping_id)\s*\(([^,()]*)\)',
      caseSensitive: false,
    ).hasMatch(text)) {
      return 'GROUPING functions are not allowed in AGGREGATE';
    }
    if (groupBy.isNotEmpty &&
        RegExp(r'\bgroup\s+by\s+all\b', caseSensitive: false).hasMatch(text)) {
      return 'GROUP BY ALL is not allowed in AGGREGATE';
    }
    return null;
  }

  /// A TRANSFORM body, SELECT, `TABLE name`, inline table, or parenthesized
  /// query.
  ///
  /// The transform body is tried first. It fails at the `USING` position for
  /// `SELECT transform(...)`, the ordinary higher-order function, so the
  /// SELECT alternative still parses that call. A builder rejection of a real
  /// transform clause falls back to the SELECT alternative and then rejects at
  /// the leftover clause.
  late final SqlGreenParser queryPrimary =
      fromStatement |
      transformQuery |
      selectBody |
      tableQuery |
      _inlineTable |
      parenQuery;

  /// `FROM fromClause lateralView* fromStatementBody*`.
  ///
  /// The FROM is the first keyword, so this alternative is distinct from the
  /// ordinary `SELECT ... FROM ...` body. A bare `FROM t` has no body and is
  /// a query primary that a pipe can consume.
  late final SqlGreenParser fromStatement = sqlNode(SqlSyn.fromStatement, [
    singlePart(fromClause),
    manyParts(singlePart(lateralView)),
    manyParts(singlePart(fromStatementBody)),
  ]);

  /// `fromStatementBody`: a transform body or a select body.
  ///
  /// The multi-insert branches reuse this rule after their `INSERT INTO`
  /// target.
  SqlGreenParser get fromStatementBody => _fromStatementBody;

  late final SqlGreenParser _fromStatementBody =
      _fromTransformBody | _fromSelectBody;

  /// `transformClause whereClause? queryOrganization` after the FROM.
  late final SqlGreenParser _fromTransformBody =
      sqlNode(SqlSyn.fromTransformBody, [
        singlePart(transformClause),
        optionalPart(whereClause),
        singlePart(queryOrganization),
      ]);

  /// `selectClause lateralView* whereClause? groupByClause? havingClause?
  /// windowClause? queryOrganization` after the FROM.
  late final SqlGreenParser _fromSelectBody = sqlNode(SqlSyn.fromSelectBody, [
    singlePart(selectClause),
    manyParts(singlePart(lateralView)),
    optionalPart(whereClause),
    optionalPart(groupByClause),
    optionalPart(havingClause),
    optionalPart(expressions.windowClauseParser),
    optionalPart(qualifyClause),
    singlePart(queryOrganization),
  ]);

  /// A transform query specification: the transform clause, then the same
  /// optional clauses a SELECT body accepts.
  late final SqlGreenParser transformQuery = sqlNode(SqlSyn.transform, [
    singlePart(transformClause),
    optionalPart(fromClause),
    manyParts(singlePart(lateralView)),
    optionalPart(whereClause),
    optionalPart(groupByClause),
    optionalPart(havingClause),
    optionalPart(expressions.windowClauseParser),
  ]);

  /// `SELECT TRANSFORM (...)` or `MAP|REDUCE ...`, with the script and formats.
  late final SqlGreenParser transformClause = sqlNode(SqlSyn.transformClause, [
    singlePart(_transformHead),
    optionalPart(rowFormat),
    optionalPart(
      sqlNode(SqlSyn.transformRecordWriter, [
        singlePart(_keyword('recordwriter')),
        singlePart(stringToken()),
      ]),
    ),
    singlePart(
      sqlNode(SqlSyn.transformUsing, [
        singlePart(_keyword('using')),
        singlePart(stringToken()),
      ]),
    ),
    optionalPart(_transformOutput),
    optionalPart(rowFormat),
    optionalPart(
      sqlNode(SqlSyn.transformRecordReader, [
        singlePart(_keyword('recordreader')),
        singlePart(stringToken()),
      ]),
    ),
  ]).flatMap((green) => _validated(green, _validateTransformClause(green)));

  /// `SELECT TRANSFORM (setQuantifier? expressions)` or
  /// `MAP|REDUCE setQuantifier? expressions`.
  late final SqlGreenParser _transformHead =
      sqlNode(SqlSyn.transformHead, [
        singlePart(_keyword('select')),
        singlePart(_keyword('transform')),
        singlePart(symbolToken('(')),
        optionalPart(_setQuantifier),
        singlePart(_transformExpressionList),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.transformHead, [
        singlePart(_keyword('map') | _keyword('reduce')),
        optionalPart(_setQuantifier),
        singlePart(_transformExpressionList),
      ]);

  /// `expression | *`, in source order.
  late final SqlGreenParser _transformExpressionList =
      sqlNode(SqlSyn.transformExpressions, [
        singlePart(_transformExpression),
        manyParts(pairParts(symbolToken(','), _transformExpression)),
      ]);

  /// A transform input expression; `*` and `qualifier.*` are expressions too.
  late final SqlGreenParser _transformExpression =
      expressions.starExpressionParser | expressions.expression;

  /// `AS (identifierSeq | colTypeList)`, `AS identifierSeq | colTypeList`, or
  /// `AS ((identifierSeq | colTypeList))`.
  late final SqlGreenParser _transformOutput =
      sqlNode(SqlSyn.transformOutput, [
        singlePart(_keyword('as')),
        singlePart(symbolToken('(')),
        singlePart(_transformOutputBody),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.transformOutput, [
        singlePart(_keyword('as')),
        singlePart(symbolToken('(')),
        singlePart(symbolToken('(')),
        singlePart(_transformOutputBody),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.transformOutput, [
        singlePart(_keyword('as')),
        singlePart(_transformOutputBody),
      ]);

  /// A typed column list before an untyped identifier list: the type parser
  /// fails on a comma, so the untyped form still matches.
  late final SqlGreenParser _transformOutputBody =
      expressions.colTypeListParser | _identifierSeq;

  /// `name, name, ...`
  late final SqlGreenParser _identifierSeq = sqlNode(SqlSyn.identifierSeq, [
    singlePart(expressions.identifierNameParser),
    manyParts(pairParts(symbolToken(','), expressions.identifierNameParser)),
  ]);

  /// `ROW FORMAT SERDE '...' [WITH SERDEPROPERTIES (...)]` or
  /// `ROW FORMAT DELIMITED ...`.
  late final SqlGreenParser rowFormat = _rowFormatSerde | _rowFormatDelimited;

  late final SqlGreenParser _rowFormatSerde = sqlNode(SqlSyn.rowFormatSerde, [
    singlePart(_keyword('row')),
    singlePart(_keyword('format')),
    singlePart(_keyword('serde')),
    singlePart(stringToken()),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('with')),
        singlePart(_keyword('serdeproperties')),
        singlePart(_propertyList),
      ]),
    ),
  ]);

  /// The `(key=value, ...)` property list, shared with the DDL TBLPROPERTIES.
  SqlGreenParser get propertyListParser => _propertyList;

  /// The same list with a required close paren.
  ///
  /// The recovering [propertyListParser] succeeds with a missing `)` at the
  /// first token it cannot place, which would hide a following expression
  /// (for example an `OPTIONS (k = 1 + 2)` value) from a later alternative.
  SqlGreenParser get strictPropertyListParser => _strictPropertyList;

  late final SqlGreenParser _propertyList = sqlNode(SqlSyn.propertyList, [
    singlePart(symbolToken('(')),
    singlePart(_property),
    manyParts(pairParts(symbolToken(','), _property)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenParser _strictPropertyList = sqlNode(SqlSyn.propertyList, [
    singlePart(symbolToken('(')),
    singlePart(_property),
    manyParts(pairParts(symbolToken(','), _property)),
    singlePart(symbolToken(')')),
  ]);

  /// `key = value` or `key value?`.
  late final SqlGreenParser _property =
      sqlNode(SqlSyn.property, [
        singlePart(_propertyKeyOrStringLit),
        singlePart(symbolToken('=')),
        singlePart(_propertyValue),
      ]) |
      sqlNode(SqlSyn.property, [
        singlePart(_propertyKeyOrStringLit),
        optionalPart(_propertyValue),
      ]);

  late final SqlGreenParser _propertyKey = sqlNode(SqlSyn.propertyKey, [
    singlePart(identifierToken()),
    manyParts(pairParts(symbolToken('.'), identifierToken())),
  ]);

  late final SqlGreenParser _propertyKeyOrStringLit =
      _propertyKey | stringToken();

  late final SqlGreenParser _propertyValue =
      numberToken() |
      (_keyword('true') | _keyword('false')) |
      expressions.stringLitParser;

  late final SqlGreenParser _rowFormatDelimited =
      sqlNode(SqlSyn.rowFormatDelimited, [
        singlePart(_keyword('row')),
        singlePart(_keyword('format')),
        singlePart(_keyword('delimited')),
        optionalPart(_fieldsOption),
        optionalPart(_collectionItemsOption),
        optionalPart(_mapKeysOption),
        optionalPart(_linesOption),
        optionalPart(_nullOption),
      ]);

  late final SqlGreenParser _fieldsOption = sqlNode(SqlSyn.rowFormatOption, [
    singlePart(_keyword('fields')),
    singlePart(_keyword('terminated')),
    singlePart(_keyword('by')),
    singlePart(stringToken()),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('escaped')),
        singlePart(_keyword('by')),
        singlePart(stringToken()),
      ]),
    ),
  ]);

  late final SqlGreenParser _collectionItemsOption =
      sqlNode(SqlSyn.rowFormatOption, [
        singlePart(_keyword('collection')),
        singlePart(_keyword('items')),
        singlePart(_keyword('terminated')),
        singlePart(_keyword('by')),
        singlePart(stringToken()),
      ]);

  late final SqlGreenParser _mapKeysOption = sqlNode(SqlSyn.rowFormatOption, [
    singlePart(_keyword('map')),
    singlePart(_keyword('keys')),
    singlePart(_keyword('terminated')),
    singlePart(_keyword('by')),
    singlePart(stringToken()),
  ]);

  late final SqlGreenParser _linesOption = sqlNode(SqlSyn.rowFormatOption, [
    singlePart(_keyword('lines')),
    singlePart(_keyword('terminated')),
    singlePart(_keyword('by')),
    singlePart(stringToken()),
  ]);

  late final SqlGreenParser _nullOption = sqlNode(SqlSyn.rowFormatOption, [
    singlePart(_keyword('null')),
    singlePart(_keyword('defined')),
    singlePart(_keyword('as')),
    singlePart(stringToken()),
  ]);

  /// The builder's checks: no quantifier, no SERDE format, and a newline-only
  /// `LINES TERMINATED BY`.
  String? _validateTransformClause(SqlGreen green) {
    final children = _greenChildren(green);
    final head = _firstGreenOfKind(children, SqlSyn.transformHead);
    if (head != null) {
      for (final child in _greenChildren(head)) {
        final token = significantToken(child);
        if (token == null || token.kind != SqlTok.keyword) continue;
        final word = token.text.toLowerCase();
        if (word == 'distinct' || word == 'all') {
          return 'TRANSFORM does not support DISTINCT or ALL';
        }
      }
    }
    for (final child in children) {
      final kind = _greenKind(child);
      if (kind == SqlSyn.rowFormatSerde) {
        return 'TRANSFORM does not support ROW FORMAT SERDE';
      }
      if (kind == SqlSyn.rowFormatDelimited) {
        final reason = _validateLinesTerminated(child);
        if (reason != null) return reason;
      }
    }
    return null;
  }

  String? _validateLinesTerminated(SqlGreen rowFormatDelimited) {
    for (final option in _greenChildren(rowFormatDelimited)) {
      if (_greenKind(option) != SqlSyn.rowFormatOption) continue;
      final optionChildren = _greenChildren(option);
      final first =
          optionChildren.isEmpty
              ? null
              : significantToken(optionChildren.first);
      if (first == null || first.text.toLowerCase() != 'lines') continue;
      final raw = firstTextOfKind(optionChildren, SqlTok.string);
      if (raw == null) return null;
      final value = decodeStringLiteral(raw);
      if (value != '\n') {
        return "LINES TERMINATED BY only supports newline '\\n'";
      }
    }
    return null;
  }

  /// The builder's checks for a `TABLESAMPLE` clause.
  String? _validateSample(SqlGreen green) {
    final children = _greenChildren(green);
    final system = _hasWord(children, 'system');
    final type =
        system
            ? SqlSampleType.system
            : _hasWord(children, 'bernoulli')
            ? SqlSampleType.bernoulli
            : null;
    final method =
        _firstGreenOfKind(children, SqlSyn.samplePercent) ??
        _firstGreenOfKind(children, SqlSyn.sampleRows) ??
        _firstGreenOfKind(children, SqlSyn.sampleBucket) ??
        _firstGreenOfKind(children, SqlSyn.sampleBytes);
    if (method == null) return 'TABLESAMPLE requires a sampling method';
    if (type == SqlSampleType.system &&
        _firstGreenOfKind(children, SqlSyn.sampleRepeatable) != null) {
      return 'SYSTEM TABLESAMPLE does not support REPEATABLE';
    }
    switch (_greenKind(method)) {
      case SqlSyn.samplePercent:
        final value = _samplePercentValueOf(method);
        if (value == null) return 'invalid TABLESAMPLE percentage';
        if (!_sampleFraction(value / 100.0)) {
          return 'sampling fraction must be on [0, 1]';
        }
      case SqlSyn.sampleRows:
        if (type == SqlSampleType.system) {
          return 'SYSTEM TABLESAMPLE does not support ROWS';
        }
      case SqlSyn.sampleBucket:
        if (type == SqlSampleType.system) {
          return 'SYSTEM TABLESAMPLE does not support BUCKET';
        }
        if (_firstGreenOfKind(_greenChildren(method), SqlSyn.sampleOn) !=
            null) {
          return 'BUCKET ... ON is not supported';
        }
        if (_sampleHasParameter(method)) return null;
        final numbers = _sampleIntegers(method);
        if (numbers.length < 2) return 'invalid TABLESAMPLE bucket';
        final denominator = numbers[1];
        if (denominator == 0 || !_sampleFraction(numbers[0] / denominator)) {
          return 'sampling fraction must be on [0, 1]';
        }
      case SqlSyn.sampleBytes:
        if (type == SqlSampleType.system) {
          return 'SYSTEM TABLESAMPLE does not support BYTES';
        }
        return 'byte-length TABLESAMPLE is not supported';
      default:
        return 'invalid TABLESAMPLE method';
    }
    return null;
  }

  /// A SELECT body, without the query-level organization.
  late final SqlGreenParser selectBody = sqlNode(SqlSyn.statement, [
    singlePart(selectClause),
    optionalPart(fromClause),
    manyParts(singlePart(lateralView)),
    optionalPart(whereClause),
    optionalPart(groupByClause),
    optionalPart(havingClause),
    optionalPart(expressions.windowClauseParser),
    optionalPart(qualifyClause),
  ]);

  /// `ORDER BY ...`, `LIMIT ...`, and `OFFSET ...` at the query level.
  ///
  /// The clauses keep the pinned grammar's order: `ORDER BY` first, then
  /// `LIMIT`, then `OFFSET`. CLUSTER BY, DISTRIBUTE BY, SORT BY, and the
  /// window clause are out of scope.
  late final SqlGreenParser queryOrganization = sqlNode(
    SqlSyn.queryOrganization,
    [
      optionalPart(orderByClause),
      optionalPart(clusterByClause),
      optionalPart(distributeByClause),
      optionalPart(sortByClause),
      optionalPart(limitClause),
      optionalPart(offsetClause),
    ],
  ).flatMap((green) => _validated(green, _validateQueryOrganization(green)));

  /// The builder's support matrix for the four result clauses.
  String? _validateQueryOrganization(SqlGreen green) {
    final children = _greenChildren(green);
    bool has(SqlSyn kind) => children.any((child) => _greenKind(child) == kind);
    final order = has(SqlSyn.orderByClause);
    final cluster = has(SqlSyn.clusterByClause);
    final distribute = has(SqlSyn.distributeByClause);
    final sort = has(SqlSyn.sortByClause);
    if (order && (cluster || distribute || sort)) {
      return 'ORDER BY cannot be combined with CLUSTER, DISTRIBUTE, or SORT BY';
    }
    if (cluster && (distribute || sort)) {
      return 'CLUSTER BY cannot be combined with DISTRIBUTE or SORT BY';
    }
    return null;
  }

  /// `TABLE name`.
  late final SqlGreenParser tableQuery = sqlNode(SqlSyn.tableQuery, [
    singlePart(_keyword('table')),
    singlePart(expressions.qualifiedNameParser),
  ]);

  /// `( query )`, with the nested query's own organization.
  late final SqlGreenParser parenQuery = sqlNode(SqlSyn.parenQuery, [
    singlePart(symbolToken('(')),
    singlePart(defer<ParseError, SqlGreen>(() => query)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  SqlGreenParser _setOpChain(
    SqlGreenParser operand,
    List<String> words,
    SqlGreenParser right,
  ) => operand.flatMap(
    (first) => _setOpTail(words, right).many.map((tails) {
      var node = first;
      for (final tail in tails) {
        node = tail(node);
      }
      return node;
    }),
  );

  Parser<ParseError, SqlGreen Function(SqlGreen)> _setOpTail(
    List<String> words,
    SqlGreenParser right,
  ) {
    SqlGreenParser? operator;
    for (final word in words) {
      final branch = _keyword(word);
      operator = operator == null ? branch : operator | branch;
    }
    return operator!
        .zip(_setQuantifier.optional)
        .flatMap(
          (pair) => right.map(
            (rhs) =>
                (SqlGreen left) => GreenTree<SqlTok, SqlSyn>(
                  SqlSyn.setOperation,
                  [left, pair.$1, if (pair.$2 != null) pair.$2!, rhs],
                ),
          ),
        );
  }

  SqlGreenParser get _setQuantifier => _keyword('all') | _keyword('distinct');

  /// Whether the next significant token is a comma.
  late final Parser<ParseError, bool> _commaAhead =
      (triviaRun.thenSkip(symbolToken(',')).lookAhead.map((_) => true)) |
      succeed<ParseError, bool>(false);

  /// `ALL` as the select quantifier, unless a comma follows. With a comma the
  /// word is the first select item, as in `SELECT all, city FROM t`.
  late final SqlGreenParser _selectAllQuantifier = _keyword('all').flatMap(
    (word) => _commaAhead.flatMap(
      (comma) =>
          comma
              ? failure<ParseError, SqlGreen>(
                CustomError('all column', Location.zero),
              )
              : succeed<ParseError, SqlGreen>(word),
    ),
  );

  /// `SELECT [hint] ... [ALL | DISTINCT] item, ...`
  late final SqlGreenParser selectClause = sqlNode(SqlSyn.selectClause, [
    singlePart(_keyword('select')),
    manyParts(singlePart(hint)),
    optionalPart(_keyword('distinct') | _selectAllQuantifier),
    selectItems,
  ]);

  /// `/*+ hintStatement (COMMA? hintStatement)* */`.
  ///
  /// The hint is parsed and kept in the green tree; lowering ignores it, so
  /// `SELECT /*+ ... */ 1` has the same AST as `SELECT 1`.
  late final SqlGreenParser hint = sqlNode(SqlSyn.hint, [
    singlePart(hentStartToken()),
    singlePart(hintStatement),
    manyParts(
      greenSeq([optionalPart(symbolToken(',')), singlePart(hintStatement)]),
    ),
    singlePart(hentEndToken()),
  ]);

  /// `simpleIdentifier` or `simpleIdentifier (expression, ...)`.
  ///
  /// The pinned parameters are `primaryExpression`; this uses the shared
  /// expression rule so the hint body does not need a second entry point.
  late final SqlGreenParser hintStatement = sqlNode(SqlSyn.hintStatement, [
    singlePart(expressions.simpleIdentifierParser),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(defer<ParseError, SqlGreen>(() => expressions.expression)),
        manyParts(
          pairParts(
            symbolToken(','),
            defer<ParseError, SqlGreen>(() => expressions.expression),
          ),
        ),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
  ]);

  /// The select list, with per-item recovery at clause boundaries.
  late final SqlGreenListParser selectItems = greenSeq([
    singlePart(expressions.recovering(selectItem)),
    manyParts(pairParts(symbolToken(','), expressions.recovering(selectItem))),
  ]);

  /// One select item: `*`, `qualifier.*`, or an expression with a
  /// optional alias or alias list.
  late final SqlGreenParser selectItem = (sqlNode(SqlSyn.selectItem, [
            singlePart(expressions.starExpressionParser),
          ]) |
          sqlNode(SqlSyn.selectItem, [
            singlePart(expressions.expression),
            optionalPart(_selectAliasParser),
          ]))
      .flatMap(
        (green) => _validated(
          green,
          validateSignedNumericLiteral(GreenNodeOps.toSource(green)),
        ),
      );

  /// `AS (name, ...)`, `AS name`, or a bare name.
  ///
  /// The bare list spelling is out of scope; all corpus statements use `AS`.
  /// A bare `INSERT` followed by `INTO` starts a multi-insert branch, so it is
  /// not a select-item alias; an explicit `AS insert` stays legal.
  late final SqlGreenParser _selectAliasParser =
      _multiAliasParser | expressions.asAliasParser | _selectBareAlias;

  late final SqlGreenParser _selectBareAlias = sqlNode(SqlSyn.alias, [
    singlePart(_selectBareAliasName),
  ]);

  late final SqlGreenParser _selectBareAliasName = expressions.aliasNameParser
      .flatMap((green) {
        if (significantText(green)?.toLowerCase() != 'insert') {
          return succeed<ParseError, SqlGreen>(green);
        }
        return _insertIntoAhead.flatMap(
          (isClause) =>
              isClause
                  ? failure<ParseError, SqlGreen>(
                    CustomError('select alias', Location.zero),
                  )
                  : succeed<ParseError, SqlGreen>(green),
        );
      });

  /// `AS (name, ...)` with one or more names.
  late final SqlGreenParser _multiAliasParser = sqlNode(SqlSyn.aliasList, [
    singlePart(_keyword('as')),
    singlePart(symbolToken('(')),
    singlePart(expressions.identifierNameParser),
    manyParts(pairParts(symbolToken(','), expressions.identifierNameParser)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `FROM relation, relation, ...`
  late final SqlGreenParser fromClause = sqlNode(SqlSyn.fromClause, [
    singlePart(_keyword('from')),
    singlePart(relationList),
  ]);

  /// `LATERAL VIEW [OUTER] generator(arg, ...) tableAlias [AS col, ...]`.
  ///
  /// The generator is the written `qualifiedName ( expression, ... )`. The
  /// table name is required; the `AS` and the column aliases are optional.
  late final SqlGreenParser lateralView = sqlNode(SqlSyn.lateralView, [
    singlePart(_keyword('lateral')),
    singlePart(_keyword('view')),
    optionalPart(_keyword('outer')),
    singlePart(_lateralGenerator),
    singlePart(expressions.identifierNameParser),
    optionalListPart(
      greenSeq([
        optionalPart(_keyword('as')),
        singlePart(expressions.identifierNameParser),
        manyParts(
          pairParts(symbolToken(','), expressions.identifierNameParser),
        ),
      ]),
    ),
  ]);

  /// `qualifiedName '(' expression, ... ')'`, lowered as a function call.
  late final SqlGreenParser _lateralGenerator = sqlNode(SqlSyn.functionCall, [
    singlePart(expressions.qualifiedNameParser),
    singlePart(symbolToken('(')),
    optionalPart(
      sqlNode(SqlSyn.functionArgs, [
        optionalListPart(expressions.expressionListParser),
      ]),
    ),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `TABLESAMPLE [(SYSTEM | BERNOULLI)] (method) [REPEATABLE (seed)]`.
  ///
  /// The builder's checks run at parse time: a method is required, `SYSTEM`
  /// rejects `REPEATABLE` and the `ROWS`/`BUCKET`/byte methods, the sampling
  /// fraction is on [0, 1], and the bucket `ON` and byte-length forms are
  /// rejected.
  late final SqlGreenParser sample = sqlNode(SqlSyn.sample, [
    singlePart(_keyword('tablesample')),
    optionalPart(_keyword('system') | _keyword('bernoulli')),
    singlePart(symbolToken('(')),
    optionalPart(_sampleMethod),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    optionalPart(_sampleRepeatable),
  ]).flatMap((green) => _validated(green, _validateSample(green)));

  /// `[MINUS] number PERCENT`, `expression ROWS`, `BUCKET ...`, or bytes.
  late final SqlGreenParser _sampleMethod =
      _sampleBucket | _samplePercent | _sampleRows | _sampleBytes;

  late final SqlGreenParser _samplePercent = sqlNode(SqlSyn.samplePercent, [
    optionalPart(symbolToken('-')),
    singlePart(_samplePercentValue),
    singlePart(_keyword('percent')),
  ]);

  late final SqlGreenParser _sampleRows = sqlNode(SqlSyn.sampleRows, [
    singlePart(defer<ParseError, SqlGreen>(() => expressions.expression)),
    singlePart(_keyword('rows')),
  ]);

  late final SqlGreenParser _sampleBucket = sqlNode(SqlSyn.sampleBucket, [
    singlePart(_keyword('bucket')),
    singlePart(expressions.integerValue),
    singlePart(_keyword('out')),
    singlePart(_keyword('of')),
    singlePart(expressions.integerValue),
    optionalPart(_sampleOn),
  ]);

  /// `ON column` or `ON function()`.
  late final SqlGreenParser _sampleOn =
      sqlNode(SqlSyn.sampleOn, [
        singlePart(_keyword('on')),
        singlePart(expressions.qualifiedNameParser),
        singlePart(symbolToken('(')),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.sampleOn, [
        singlePart(_keyword('on')),
        singlePart(expressions.identifierNameParser),
      ]);

  late final SqlGreenParser _sampleBytes = sqlNode(SqlSyn.sampleBytes, [
    singlePart(defer<ParseError, SqlGreen>(() => expressions.expression)),
  ]);

  late final SqlGreenParser _sampleRepeatable =
      sqlNode(SqlSyn.sampleRepeatable, [
        singlePart(_keyword('repeatable')),
        singlePart(symbolToken('(')),
        singlePart(expressions.integerValue),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  /// An integer or a decimal with a dot: `integerValue | DECIMAL_VALUE`.
  late final SqlGreenParser _samplePercentValue = numberToken().flatMap((
    green,
  ) {
    final text = significantText(green) ?? '';
    final ok = RegExp(r'^(?:[0-9]+|[0-9]+\.[0-9]*|\.[0-9]+)$').hasMatch(text);
    return ok
        ? succeed<ParseError, SqlGreen>(green)
        : failure<ParseError, SqlGreen>(
          CustomError('sample percentage', Location.zero),
        ).expect('percentage');
  });

  /// A `TABLESAMPLE (` after the relation commits to the sample clause, so a
  /// malformed method fails the relation instead of becoming an alias whose
  /// column list happens to parse.
  late final Parser<ParseError, List<SqlGreen>> _samplePart = _sampleFollows
      .flatMap(
        (follows) =>
            follows
                ? singlePart(sample)
                : succeed<ParseError, List<SqlGreen>>(const <SqlGreen>[]),
      );

  late final Parser<ParseError, bool> _sampleFollows =
      _keyword('tablesample')
          .zip((_keyword('system') | _keyword('bernoulli')).optional)
          .thenSkip(symbolToken('('))
          .lookAhead
          .map((_) => true) |
      succeed<ParseError, bool>(false);

  /// One or more relations separated by commas.
  late final SqlGreenParser relationList = sqlNode(SqlSyn.relationList, [
    singlePart(relation),
    manyParts(pairParts(symbolToken(','), relation)),
  ]);

  /// `LATERAL? relationPrimary relationExtension*`
  late final SqlGreenParser relation = sqlNode(SqlSyn.relation, [
    optionalPart(_keyword('lateral')),
    singlePart(relationPrimary),
    manyParts(singlePart(_relationExtension)),
  ]);

  /// A join, pivot, or unpivot applied to the relation on its left.
  late final SqlGreenParser _relationExtension =
      joinRelation | pivotClause | unpivotClause;

  /// A stream relation, changelog relation, table, subquery, parenthesized
  /// relation, inline table, or table function.
  ///
  /// The pinned order is stream, changelog, table, aliased query, aliased
  /// relation, inline table, table function. Two guards stand in for Spark's
  /// parse-token prediction: the table name rejects the `VALUES` inline-table
  /// head, and a name followed by `(` is left to the table function.
  late final SqlGreenParser relationPrimary =
      _streamPrimary |
      _changelogPrimary |
      _tablePrimary |
      _subqueryPrimary |
      _parenRelationPrimary |
      _inlineTablePrimary |
      _tableFunctionPrimary;

  late final SqlGreenParser _streamPrimary = sqlNode(SqlSyn.relationPrimary, [
    singlePart(relationClauses.streamRelationPrimary),
  ]);

  late final SqlGreenParser _inlineTablePrimary = sqlNode(
    SqlSyn.relationPrimary,
    [singlePart(_inlineTable)],
  );

  late final SqlGreenParser _tableFunctionPrimary = sqlNode(
    SqlSyn.relationPrimary,
    [singlePart(relationClauses.tableFunctionCallWithTrailingClauses)],
  );

  late final SqlGreenParser _subqueryPrimary = sqlNode(SqlSyn.relationPrimary, [
    singlePart(symbolToken('(')),
    singlePart(defer(() => query)),
    // A real close paren is required so a parenthesized join whose first
    // relation is a subquery falls through to `_parenRelationPrimary`.
    singlePart(symbolToken(')')),
    _samplePart,
    optionalPart(relationClauses.watermarkClause),
    optionalPart(tableAliasParser),
  ]);

  late final SqlGreenParser _parenRelationPrimary =
      sqlNode(SqlSyn.relationPrimary, [
        singlePart(symbolToken('(')),
        singlePart(defer(() => relation)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        _samplePart,
        optionalPart(relationClauses.watermarkClause),
        optionalPart(tableAliasParser),
      ]);

  late final SqlGreenParser _tablePrimary = sqlNode(SqlSyn.relationPrimary, [
    singlePart(_tableName),
    optionalPart(relationClauses.temporalClause),
    optionalPart(relationClauses.optionsClause),
    _samplePart,
    optionalPart(relationClauses.watermarkClause),
    optionalPart(tableAliasParser),
  ]).flatMap((green) {
    // `values` is the one table name that the inline table can also claim.
    // The pinned alternative order keeps the table when the next token can
    // follow a relation, and lets the inline table try otherwise.
    if (!_isSinglePartValues(green)) {
      return succeed<ParseError, SqlGreen>(green);
    }
    return relationClauses.relationFollow.map((_) => green);
  });

  /// The table name of a table relation.
  ///
  /// A name followed by `(` is a table function call, so it is left to the
  /// later relation alternatives.
  late final SqlGreenParser _tableName = expressions.qualifiedNameParser
      .flatMap(
        (name) => symbolToken(
          '(',
        ).notFollowedBy.skipThen(succeed<ParseError, SqlGreen>(name)),
      );

  /// Whether [green] is a table relation whose name is the single-part
  /// `values`.
  bool _isSinglePartValues(SqlGreen green) {
    for (final child in _greenChildren(green)) {
      if (syntaxKindOf(child) != SqlSyn.qualifiedName) continue;
      final parts = _greenChildren(child);
      return parts.isNotEmpty &&
          _identifierCount(child) == 1 &&
          _identifierNameText(parts.first)?.toLowerCase() == 'values';
    }
    return false;
  }

  /// `identifierReference CHANGES FROM ... optionsClause? tableAlias`.
  late final SqlGreenParser _changelogPrimary = sqlNode(
    SqlSyn.relationPrimary,
    [singlePart(_changelogRelation)],
  );

  late final SqlGreenParser _changelogRelation =
      sqlNode(SqlSyn.changelogRelation, [
        singlePart(expressions.qualifiedNameParser),
        singlePart(relationClauses.changesClause),
        optionalPart(relationClauses.optionsClause),
        optionalPart(tableAliasParser),
      ]);

  /// `VALUES expr, expr, ... [alias]`
  late final SqlGreenParser _inlineTable = sqlNode(SqlSyn.inlineTable, [
    singlePart(_keyword('values')),
    singlePart(_inlineRow),
    manyParts(pairParts(symbolToken(','), _inlineRow)),
    optionalPart(tableAliasParser | _inlineTableColumnAlias),
  ]).flatMap((green) {
    final widths = <int>[];
    int? aliasWidth;
    final children =
        green is GreenTree<SqlTok, SqlSyn>
            ? green.children
            : const <GreenNode<SqlTok, SqlSyn>>[];
    for (final child in children) {
      if (child is GreenTree<SqlTok, SqlSyn>) {
        if (child.kind == SqlSyn.inlineRow) {
          widths.add(_inlineRowWidth(child));
        } else if (child.kind == SqlSyn.tableAlias ||
            child.kind == SqlSyn.inlineTableAlias) {
          aliasWidth = _aliasWidth(child);
        }
      }
    }
    return _validated(
      green,
      validateInlineTable(widths, aliasWidth) ?? _validateInlineCasts(green),
    );
  });

  /// `AS (name, ...)` on an inline table, with no table name.
  late final SqlGreenParser _inlineTableColumnAlias = sqlNode(
    SqlSyn.inlineTableAlias,
    [singlePart(_keyword('as')), singlePart(columnList)],
  );

  /// One inline-table row: `(expr, ...)` or a single expression.
  late final SqlGreenParser _inlineRow =
      sqlNode(SqlSyn.inlineRow, [
        singlePart(symbolToken('(')),
        singlePart(expressions.namedExpressionParser),
        manyParts(
          pairParts(symbolToken(','), expressions.namedExpressionParser),
        ),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.inlineRow, [singlePart(expressions.expression)]);

  /// A table-valued function call with an optional alias.
  ///
  /// A table function call without a trailing alias or streaming clauses.
  ///
  /// The ordinary name is tried first, so `IDENTIFIER('arg')` stays a table
  /// function named `IDENTIFIER` with one argument. Only when that form fails
  /// does the identifier-lite name form try `IDENTIFIER(expression)(args)`.
  late final SqlGreenParser tableFunctionCall =
      _tableFunctionCallWith(_tableFunctionName).flatMap(
        (green) => _parenAhead.flatMap(
          (open) =>
              open
                  ? failure<ParseError, SqlGreen>(
                    CustomError('table function name', Location.zero),
                  )
                  : succeed<ParseError, SqlGreen>(green),
        ),
      ) |
      _tableFunctionCallWith(expressions.identifierLiteNameParser);

  SqlGreenParser _tableFunctionCallWith(SqlGreenParser name) =>
      sqlNode(SqlSyn.tableFunctionCall, [
        singlePart(name),
        singlePart(symbolToken('(')),
        optionalPart(
          sqlNode(SqlSyn.functionArgs, [
            optionalListPart(expressions.functionArgumentListParser),
          ]),
        ),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  /// A table-function name.
  ///
  /// `VALUES` is not a table-function name. When it is followed by `(`, it is
  /// an inline table; a failed inline-table validation must fail the relation
  /// rather than fall through to a table function named `VALUES`.
  late final SqlGreenParser _tableFunctionName = expressions.qualifiedNameParser
      .flatMap((name) {
        final parts = _greenChildren(name);
        if (parts.isNotEmpty &&
            _identifierCount(name) == 1 &&
            _identifierNameText(parts.first)?.toLowerCase() == 'values') {
          return failure<ParseError, SqlGreen>(
            CustomError('table function name', Location.zero),
          );
        }
        return succeed<ParseError, SqlGreen>(name);
      });

  /// `LK? JOIN LATERAL? relationPrimary [joinCriteria | nearestByClause]`
  late final SqlGreenParser joinRelation = sqlNode(SqlSyn.join, [
    optionalPart(_keyword('natural')),
    singlePart(joinType),
    singlePart(_keyword('join')),
    optionalPart(_keyword('lateral')),
    singlePart(relationPrimary),
    optionalPart(joinCriteria | nearestByClause),
  ]).flatMap((green) {
    var natural = false;
    var lateral = false;
    var using = false;
    final children =
        green is GreenTree<SqlTok, SqlSyn>
            ? green.children
            : const <GreenNode<SqlTok, SqlSyn>>[];
    for (final child in children) {
      final text = significantText(child)?.toLowerCase();
      if (text == 'natural') natural = true;
      if (text == 'lateral') lateral = true;
      if (child is GreenTree<SqlTok, SqlSyn> &&
          child.kind == SqlSyn.joinCriteria &&
          _containsKeyword(child, 'using')) {
        using = true;
      }
    }
    final nearestNode = firstOfKind(children, SqlSyn.nearestByClause);
    if (nearestNode != null) {
      final nearestChildren = childrenOf(nearestNode);
      final countText = firstTextOfKind(nearestChildren, SqlTok.number);
      final count = countText == null ? 1 : int.tryParse(countText);
      final typeNode = firstOfKind(children, SqlSyn.joinType);
      final typeChildren =
          typeNode == null ? const <SqlGreen>[] : childrenOf(typeNode);
      final reason =
          count == null
              ? 'invalid NEAREST BY count'
              : _validateNearestJoin(
                lateral: lateral,
                typeChildren: typeChildren,
                k: count,
              );
      return _validated(green, reason);
    }
    return _validated(
      green,
      validateLateralJoin(natural: natural, lateral: lateral, using: using),
    );
  });

  /// `CROSS`, `INNER`, `LEFT [OUTER | SEMI | ANTI]`, `RIGHT [OUTER]`,
  /// `FULL [OUTER]`, bare `SEMI`/`ANTI`, or empty.
  late final SqlGreenParser joinType = sqlNode(SqlSyn.joinType, [
    _joinTypeParts,
  ]);

  late final Parser<ParseError, List<SqlGreen>> _joinTypeParts =
      _keywords(['cross']) |
      _keywords(['inner']) |
      _keywords(['left', 'outer']) |
      _keywords(['left', 'semi']) |
      _keywords(['left', 'anti']) |
      _keywords(['left']) |
      _keywords(['right', 'outer']) |
      _keywords(['right']) |
      _keywords(['full', 'outer']) |
      _keywords(['full']) |
      _keywords(['semi']) |
      _keywords(['anti']) |
      succeed<ParseError, List<SqlGreen>>(const []);

  /// `ON expr` or `USING (name, ...)`.
  late final SqlGreenParser joinCriteria =
      sqlNode(SqlSyn.joinCriteria, [
        singlePart(_keyword('on')),
        singlePart(expressions.expression),
      ]) |
      sqlNode(SqlSyn.joinCriteria, [
        singlePart(_keyword('using')),
        singlePart(columnList),
      ]);

  /// `(APPROX | EXACT) NEAREST [k] BY (DISTANCE | SIMILARITY) expression`.
  late final SqlGreenParser nearestByClause = sqlNode(SqlSyn.nearestByClause, [
    singlePart(_keyword('approx') | _keyword('exact')),
    singlePart(_keyword('nearest')),
    optionalPart(_nearestCount),
    singlePart(_keyword('by')),
    singlePart(_keyword('distance') | _keyword('similarity')),
    singlePart(expressions.expression),
  ]);

  /// The optional `k`; an unsigned integer literal only.
  late final SqlGreenParser _nearestCount = numberToken().flatMap((green) {
    final text = significantText(green) ?? '';
    return RegExp(r'^[0-9]+$').hasMatch(text)
        ? succeed<ParseError, SqlGreen>(green)
        : failure<ParseError, SqlGreen>(
          CustomError('nearest count', Location.zero),
        ).expect('integer nearest count');
  });

  /// `AS? alias [(column, ...)]`
  ///
  /// `AS` disambiguates, so it accepts any strict identifier, including
  /// nonReserved words such as `partition`. An implicit alias also stops at
  /// the clause words in [aliasStopWords].
  late final SqlGreenParser tableAliasParser = tableAliasStoppingAt(const {});

  /// The table alias rule, with [extraStopWords] also ending an implicit
  /// alias.
  ///
  /// The `UPDATE` target uses this to stop at `SET`, which is a nonReserved
  /// word and would otherwise be read as the alias.
  SqlGreenParser tableAliasStoppingAt(Set<String> extraStopWords) =>
      sqlNode(SqlSyn.tableAlias, [
        singlePart(_keyword('as')),
        singlePart(_tableAliasName),
        optionalPart(columnList),
      ]) |
      sqlNode(SqlSyn.tableAlias, [
        singlePart(_implicitTableAliasName(extraStopWords)),
        optionalPart(columnList),
      ]);

  /// An explicit alias name: a strict identifier or `IDENTIFIER('...')`.
  ///
  /// The identifier-lite form is resolved with the single-part rule; a bare
  /// strict non-reserved word (`join`, `left`, ...) is not an alias.
  late final SqlGreenParser _tableAliasName = expressions.identifierNameParser
      .flatMap((green) {
        final text = _identifierNameText(green);
        if (text == null || text.startsWith('`')) {
          return succeed<ParseError, SqlGreen>(green);
        }
        if (strictNonReservedWords.contains(text.toLowerCase())) {
          return failure<ParseError, SqlGreen>(
            CustomError('table alias', Location.zero),
          ).expect('table alias');
        }
        return succeed<ParseError, SqlGreen>(green);
      });

  /// A table alias name without `AS`: strict, and not a clause word.
  ///
  /// `SELECT` is not an implicit table alias because it starts a
  /// `FROM`-statement body; an explicit `AS select` still parses. `PIVOT` and
  /// `UNPIVOT` stay legal aliases (`FROM t pivot`) unless the clause body
  /// follows, which starts the clause. [extraStopWords] joins
  /// [aliasStopWords] for a caller that owns its own clause word.
  SqlGreenParser _implicitTableAliasName(Set<String> extraStopWords) =>
      expressions.strictIdentifierParser.flatMap((green) {
        final tokenText = significantText(green)?.toLowerCase();
        final quotedText =
            tokenText == null
                ? _quotedIdentifierText(green)?.toLowerCase()
                : null;
        final text = tokenText ?? quotedText;
        final quoted =
            tokenText != null ? tokenText.startsWith('`') : quotedText != null;
        if (text == null ||
            (!quoted &&
                (text == 'select' ||
                    text == 'map' ||
                    text == 'reduce' ||
                    aliasStopWords.contains(text) ||
                    extraStopWords.contains(text)))) {
          return failure<ParseError, SqlGreen>(
            CustomError('table alias', Location.zero),
          );
        }
        if (!quoted && (text == 'pivot' || text == 'unpivot')) {
          final ahead = text == 'pivot' ? _parenAhead : _unpivotBodyAhead;
          return ahead.flatMap(
            (isClause) =>
                isClause
                    ? failure<ParseError, SqlGreen>(
                      CustomError('table alias', Location.zero),
                    )
                    : succeed<ParseError, SqlGreen>(green),
          );
        }
        if (!quoted && text == 'insert') {
          return _insertIntoAhead.flatMap(
            (isClause) =>
                isClause
                    ? failure<ParseError, SqlGreen>(
                      CustomError('table alias', Location.zero),
                    )
                    : succeed<ParseError, SqlGreen>(green),
          );
        }
        if (!quoted && (text == 'approx' || text == 'exact')) {
          return _nearestAhead.flatMap(
            (isClause) =>
                isClause
                    ? failure<ParseError, SqlGreen>(
                      CustomError('table alias', Location.zero),
                    )
                    : succeed<ParseError, SqlGreen>(green),
          );
        }
        return succeed<ParseError, SqlGreen>(green);
      });

  /// The text of a double-quoted identifier name node, or null.
  String? _quotedIdentifierText(SqlGreen green) {
    for (final child in _greenChildren(green)) {
      final token = significantToken(child);
      if (token != null && token.kind == SqlTok.string) return token.text;
    }
    return null;
  }

  /// Whether the next significant token is `(`.
  late final Parser<ParseError, bool> _parenAhead =
      (symbolToken('(').lookAhead.map((_) => true)) |
      succeed<ParseError, bool>(false);

  /// Whether `NEAREST` follows, so `APPROX`/`EXACT` starts a nearest clause.
  late final Parser<ParseError, bool> _nearestAhead =
      (triviaRun.thenSkip(_keyword('nearest')).lookAhead.map((_) => true)) |
      succeed<ParseError, bool>(false);

  /// Whether `INTO` follows, so `INSERT` starts a multi-insert branch rather
  /// than a relation alias.
  late final Parser<ParseError, bool> _insertIntoAhead =
      (triviaRun.thenSkip(_keyword('into')).lookAhead.map((_) => true)) |
      succeed<ParseError, bool>(false);

  /// Whether the next tokens start an unpivot body: `(`, `INCLUDE`, or
  /// `EXCLUDE`.
  late final Parser<ParseError, bool> _unpivotBodyAhead =
      (triviaRun
          .thenSkip(
            symbolToken('(') | _keyword('include') | _keyword('exclude'),
          )
          .lookAhead
          .map((_) => true)) |
      succeed<ParseError, bool>(false);

  /// Whether a `PIVOT (` or `UNPIVOT ...` clause starts at the current
  /// position.
  late final Parser<ParseError, bool> _pivotClauseAhead =
      (triviaRun
          .thenSkip(
            (_keyword('pivot').thenSkip(symbolToken('('))) |
                (_keyword('unpivot').thenSkip(
                  symbolToken('(') | _keyword('include') | _keyword('exclude'),
                )),
          )
          .lookAhead
          .map((_) => true)) |
      succeed<ParseError, bool>(false);

  /// `(name, name, ...)` used by table aliases and `USING`.
  late final SqlGreenParser columnList = sqlNode(SqlSyn.columnList, [
    singlePart(symbolToken('(')),
    singlePart(expressions.identifierNameParser),
    manyParts(pairParts(symbolToken(','), expressions.identifierNameParser)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `PIVOT (aggregates FOR columns IN (values)) [alias]`
  late final SqlGreenParser pivotClause = sqlNode(SqlSyn.pivotClause, [
    singlePart(_keyword('pivot')),
    singlePart(symbolToken('(')),
    _pivotAggregates,
    singlePart(_keyword('for')),
    singlePart(_pivotColumn),
    singlePart(_keyword('in')),
    singlePart(symbolToken('(')),
    singlePart(_pivotValue),
    manyParts(pairParts(symbolToken(','), _pivotValue)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    optionalPart(_clauseAlias),
  ]);

  /// `namedExpression, ...` with at least one item.
  late final SqlGreenListParser _pivotAggregates = greenSeq([
    singlePart(_pivotAggregate),
    manyParts(pairParts(symbolToken(','), _pivotAggregate)),
  ]);

  /// `expression [AS? alias]`, where a bare `FOR` is the clause keyword and
  /// not an alias.
  late final SqlGreenParser _pivotAggregate = sqlNode(SqlSyn.namedExpression, [
    singlePart(expressions.expression),
    optionalPart(_pivotAggregateAlias),
  ]);

  late final SqlGreenParser _pivotAggregateAlias =
      expressions.asAliasParser |
      sqlNode(SqlSyn.alias, [
        singlePart(
          expressions.aliasNameParser.flatMap((green) {
            final text = significantText(green)?.toLowerCase();
            return text == 'for'
                ? failure<ParseError, SqlGreen>(
                  CustomError('alias', Location.zero),
                )
                : succeed<ParseError, SqlGreen>(green);
          }),
        ),
      ]);

  /// One `FOR` column or a parenthesised column list.
  late final SqlGreenParser _pivotColumn =
      sqlNode(SqlSyn.pivotColumn, [
        singlePart(symbolToken('(')),
        singlePart(expressions.qualifiedNameParser),
        manyParts(pairParts(symbolToken(','), expressions.qualifiedNameParser)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.pivotColumn, [
        singlePart(expressions.qualifiedNameParser),
      ]);

  /// `expression [AS? alias]`.
  late final SqlGreenParser _pivotValue = sqlNode(SqlSyn.pivotValue, [
    singlePart(expressions.expression),
    optionalPart(expressions.aliasParser),
  ]);

  /// `UNPIVOT [INCLUDE | EXCLUDE NULLS] (operator) [alias]`.
  late final SqlGreenParser unpivotClause = sqlNode(SqlSyn.unpivotClause, [
    singlePart(_keyword('unpivot')),
    optionalPart(_unpivotNullClause),
    singlePart(symbolToken('(')),
    singlePart(_unpivotOperator),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    optionalPart(_clauseAlias),
  ]);

  /// `INCLUDE NULLS` or `EXCLUDE NULLS`.
  late final SqlGreenParser _unpivotNullClause =
      sqlNode(SqlSyn.unpivotNullClause, [
        singlePart(_keyword('include') | _keyword('exclude')),
        singlePart(_keyword('nulls')),
      ]);

  /// The single- or multi-value operator. The multi form starts with `(`.
  late final SqlGreenParser _unpivotOperator = _unpivotMulti | _unpivotSingle;

  /// `value FOR name IN (column [AS? alias], ...)`.
  late final SqlGreenParser _unpivotSingle =
      sqlNode(SqlSyn.unpivotSingleValueColumnClause, [
        singlePart(_unpivotValueColumn),
        singlePart(_keyword('for')),
        singlePart(_unpivotNameColumn),
        singlePart(_keyword('in')),
        singlePart(symbolToken('(')),
        singlePart(_unpivotColumnAndAlias),
        manyParts(pairParts(symbolToken(','), _unpivotColumnAndAlias)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  /// `(value, ...) FOR name IN ((column, ...) [alias], ...)`.
  late final SqlGreenParser _unpivotMulti =
      sqlNode(SqlSyn.unpivotMultiValueColumnClause, [
        singlePart(symbolToken('(')),
        singlePart(_unpivotValueColumn),
        manyParts(pairParts(symbolToken(','), _unpivotValueColumn)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        singlePart(_keyword('for')),
        singlePart(_unpivotNameColumn),
        singlePart(_keyword('in')),
        singlePart(symbolToken('(')),
        singlePart(_unpivotColumnSet),
        manyParts(pairParts(symbolToken(','), _unpivotColumnSet)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  /// `(column, ...) [alias]` in a multi-value unpivot.
  late final SqlGreenParser _unpivotColumnSet =
      sqlNode(SqlSyn.unpivotColumnSet, [
        singlePart(symbolToken('(')),
        singlePart(_unpivotColumn),
        manyParts(pairParts(symbolToken(','), _unpivotColumn)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        optionalPart(_columnAlias),
      ]);

  /// `column [AS? alias]` in a single-value unpivot.
  late final SqlGreenParser _unpivotColumnAndAlias = sqlNode(
    SqlSyn.unpivotColumnAndAlias,
    [singlePart(_unpivotColumn), optionalPart(_columnAlias)],
  );

  /// An unpivot value or name column: a single identifier.
  late final SqlGreenParser _unpivotValueColumn = sqlNode(
    SqlSyn.unpivotValueColumn,
    [singlePart(expressions.identifierNameParser)],
  );

  late final SqlGreenParser _unpivotNameColumn = sqlNode(
    SqlSyn.unpivotNameColumn,
    [singlePart(expressions.identifierNameParser)],
  );

  /// An unpivoted column: a dotted name.
  late final SqlGreenParser _unpivotColumn = sqlNode(SqlSyn.unpivotColumn, [
    singlePart(expressions.qualifiedNameParser),
  ]);

  /// `AS? identifier` on a pivot or unpivot clause or column.
  ///
  /// The clause form stops at a following clause or `PIVOT (`/`UNPIVOT (`;
  /// the column form is followed by `,` or `)` and needs no stop set.
  late final SqlGreenParser _clauseAlias =
      sqlNode(SqlSyn.alias, [
        singlePart(_keyword('as')),
        singlePart(expressions.identifierNameParser),
      ]) |
      sqlNode(SqlSyn.alias, [singlePart(_bareClauseAliasName)]);

  late final SqlGreenParser _bareClauseAliasName = expressions
      .identifierNameParser
      .flatMap((green) {
        final text = _identifierNameText(green);
        if (text == null || text.startsWith('`')) {
          return succeed<ParseError, SqlGreen>(green);
        }
        final lower = text.toLowerCase();
        if (aliasStopWords.contains(lower)) {
          return failure<ParseError, SqlGreen>(
            CustomError('alias', Location.zero),
          );
        }
        if (lower == 'pivot' || lower == 'unpivot') {
          final ahead = lower == 'pivot' ? _parenAhead : _unpivotBodyAhead;
          return ahead.flatMap(
            (isClause) =>
                isClause
                    ? failure<ParseError, SqlGreen>(
                      CustomError('alias', Location.zero),
                    )
                    : succeed<ParseError, SqlGreen>(green),
          );
        }
        return succeed<ParseError, SqlGreen>(green);
      });

  late final SqlGreenParser _columnAlias =
      sqlNode(SqlSyn.alias, [
        singlePart(_keyword('as')),
        singlePart(expressions.identifierNameParser),
      ]) |
      sqlNode(SqlSyn.alias, [singlePart(expressions.identifierNameParser)]);

  /// The identifier text of an `identifierName` green, or null for the
  /// `IDENTIFIER('...')` form.
  String? _identifierNameText(SqlGreen green) {
    for (final child in _greenChildren(green)) {
      final token = significantToken(child);
      if (token != null && token.kind == SqlTok.identifier) return token.text;
    }
    return null;
  }

  Parser<ParseError, List<SqlGreen>> _keywords(List<String> words) =>
      greenSeq([for (final word in words) singlePart(_keyword(word))]);

  /// `WHERE expr`
  late final SqlGreenParser whereClause = sqlNode(SqlSyn.whereClause, [
    singlePart(_keyword('where')),
    singlePart(expressions.expression),
  ]);

  /// `GROUP BY item, ... [suffix]`
  ///
  /// One parser for the SELECT body, the pipe SELECT, and the pipe AGGREGATE.
  /// The grammar matches Spark's `aggregationClause`: a comma-separated list
  /// of grouping analytics or named expressions, or an all-plain list with a
  /// `WITH ROLLUP`, `WITH CUBE`, or `GROUPING SETS (...)` suffix.
  late final SqlGreenParser groupByClause = _groupByClauseParser(
    aliases: false,
  );

  SqlGreenParser _groupByClauseParser({required bool aliases}) => sqlNode(
    SqlSyn.groupByClause,
    [singlePart(_keyword('group')), singlePart(_keyword('by')), _groupByItems],
  ).flatMap(
    (green) => _validated(green, _validateGroupBy(green, aliases: aliases)),
  );

  late final Parser<ParseError, List<SqlGreen>> _groupByItems = greenSeq([
    singlePart(_groupByItem),
    manyParts(pairParts(symbolToken(','), _groupByItem)),
    optionalListPart(singlePart(_groupBySuffix)),
  ]);

  late final SqlGreenParser _groupByItem =
      _groupingAnalytics | _groupingExpression;

  /// A plain GROUP BY item. An alias is parsed in every context and rejected
  /// later where Spark sets `allowNamedGroupingExpressions = false`.
  late final SqlGreenParser _groupingExpression = sqlNode(
    SqlSyn.groupingExpression,
    [singlePart(expressions.expression), optionalPart(_groupingAlias)],
  );

  /// `AS name` or a bare name that cannot start a suffix.
  late final SqlGreenParser _groupingAlias =
      expressions.asAliasParser | _groupingBareAlias;

  late final SqlGreenParser _groupingBareAlias = sqlNode(SqlSyn.alias, [
    singlePart(_groupingBareAliasName),
  ]);

  late final SqlGreenParser _groupingBareAliasName = identifierToken().flatMap((
    green,
  ) {
    final text = significantText(green)?.toLowerCase();
    if (text == null ||
        (!text.startsWith('`') &&
            (_groupingStopWords.contains(text) ||
                aliasStopWords.contains(text)))) {
      return failure<ParseError, SqlGreen>(
        CustomError('grouping alias', Location.zero),
      );
    }
    return succeed<ParseError, SqlGreen>(green);
  });

  /// `ROLLUP(...)`, `CUBE(...)`, or `GROUPING SETS (...)`.
  late final SqlGreenParser _groupingAnalytics =
      _rollupOrCube | _groupingSetsAnalytics;

  late final SqlGreenParser _rollupOrCube = sqlNode(SqlSyn.groupingAnalytics, [
    singlePart(_keyword('rollup') | _keyword('cube')),
    singlePart(symbolToken('(')),
    optionalListPart(
      greenSeq([
        singlePart(_groupingSet),
        manyParts(pairParts(symbolToken(','), _groupingSet)),
      ]),
    ),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenParser _groupingSetsAnalytics = sqlNode(
    SqlSyn.groupingAnalytics,
    [
      singlePart(_keyword('grouping')),
      singlePart(_keyword('sets')),
      singlePart(symbolToken('(')),
      greenSeq([
        singlePart(_groupingElement),
        manyParts(pairParts(symbolToken(','), _groupingElement)),
      ]),
      singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    ],
  );

  /// A nested analytics form or one grouping set.
  ///
  /// The analytics branch is deferred: grouping sets contain elements, an
  /// element may contain nested analytics, and the cycle would otherwise
  /// construct the grammar forever.
  late final SqlGreenParser _groupingElement =
      sqlNode(SqlSyn.groupingElement, [
        singlePart(defer<ParseError, SqlGreen>(() => _groupingAnalytics)),
      ]) |
      sqlNode(SqlSyn.groupingElement, [singlePart(_groupingSet)]);

  /// `(expr, ...)` or a bare expression, normalized to a one-element set.
  late final SqlGreenParser _groupingSet =
      sqlNode(SqlSyn.groupingSet, [
        singlePart(symbolToken('(')),
        optionalListPart(expressions.expressionListParser),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]) |
      sqlNode(SqlSyn.groupingSet, [singlePart(expressions.expression)]);

  /// `WITH ROLLUP`, `WITH CUBE`, or `GROUPING SETS (...)` after a plain list.
  late final SqlGreenParser _groupBySuffix =
      sqlNode(SqlSyn.groupingSuffix, [
        singlePart(_keyword('with')),
        singlePart(_keyword('rollup') | _keyword('cube')),
      ]) |
      sqlNode(SqlSyn.groupingSuffix, [singlePart(_groupingSetsAnalytics)]);

  /// Whether analytics must appear after the plain list, not inside it.
  String? _validateGroupBy(SqlGreen green, {required bool aliases}) {
    final children = _greenChildren(green);
    final suffix = _firstGreenOfKind(children, SqlSyn.groupingSuffix);
    final analytics =
        children
            .where((child) => _greenKind(child) == SqlSyn.groupingAnalytics)
            .toList();
    if (suffix != null && analytics.isNotEmpty) {
      return 'a grouping suffix cannot follow a grouping-analytics item';
    }
    if (!aliases) {
      for (final child in children) {
        if (_greenKind(child) != SqlSyn.groupingExpression) continue;
        if (_firstGreenOfKind(_greenChildren(child), SqlSyn.alias) != null) {
          return 'a GROUP BY alias is not allowed here';
        }
      }
    }
    for (final child in analytics) {
      final reason = _validateGroupingAnalytics(child);
      if (reason != null) return reason;
    }
    if (suffix != null) {
      final nested = _firstGreenOfKind(
        _greenChildren(suffix),
        SqlSyn.groupingAnalytics,
      );
      if (nested != null) {
        final reason = _validateGroupingAnalytics(nested);
        if (reason != null) return reason;
      }
    }
    return null;
  }

  String? _validateGroupingAnalytics(SqlGreen node) {
    final children = _greenChildren(node);
    final words = <String>{};
    for (final child in children) {
      final token = significantToken(child);
      if (token != null && token.kind == SqlTok.keyword) {
        words.add(token.text.toLowerCase());
      }
    }
    if (words.contains('rollup') || words.contains('cube')) {
      final sets =
          children
              .where((child) => _greenKind(child) == SqlSyn.groupingSet)
              .toList();
      if (sets.isEmpty) {
        return 'ROLLUP and CUBE require at least one grouping set';
      }
      for (final set in sets) {
        final count =
            _greenChildren(set)
                .where((child) => expressionKinds.contains(_greenKind(child)))
                .length;
        if (count == 0) {
          return 'ROLLUP and CUBE do not accept an empty grouping set';
        }
      }
    }
    for (final child in children) {
      final kind = _greenKind(child);
      if (kind == SqlSyn.groupingAnalytics) {
        final reason = _validateGroupingAnalytics(child);
        if (reason != null) return reason;
      } else if (kind == SqlSyn.groupingElement) {
        for (final nested in _greenChildren(child)) {
          if (_greenKind(nested) != SqlSyn.groupingAnalytics) continue;
          final reason = _validateGroupingAnalytics(nested);
          if (reason != null) return reason;
        }
      }
    }
    return null;
  }

  /// `HAVING expr`
  late final SqlGreenParser havingClause = sqlNode(SqlSyn.havingClause, [
    singlePart(_keyword('having')),
    singlePart(expressions.expression),
  ]);

  /// `QUALIFY booleanExpression`
  late final SqlGreenParser qualifyClause = sqlNode(SqlSyn.qualifyClause, [
    singlePart(_keyword('qualify')),
    singlePart(expressions.expression),
  ]);

  /// `ORDER BY sortItem, ...`
  late final SqlGreenParser orderByClause = sqlNode(SqlSyn.orderByClause, [
    singlePart(_keyword('order')),
    singlePart(_keyword('by')),
    expressions.sortKeyListParser,
  ]);

  /// `CLUSTER BY expression, ...`
  late final SqlGreenParser clusterByClause = sqlNode(SqlSyn.clusterByClause, [
    singlePart(_keyword('cluster')),
    singlePart(_keyword('by')),
    expressions.expressionListParser,
  ]);

  /// `DISTRIBUTE BY expression, ...`
  late final SqlGreenParser distributeByClause =
      sqlNode(SqlSyn.distributeByClause, [
        singlePart(_keyword('distribute')),
        singlePart(_keyword('by')),
        expressions.expressionListParser,
      ]);

  /// `SORT BY sortItem, ...`
  late final SqlGreenParser sortByClause = sqlNode(SqlSyn.sortByClause, [
    singlePart(_keyword('sort')),
    singlePart(_keyword('by')),
    expressions.sortKeyListParser,
  ]);

  /// `LIMIT ALL` or `LIMIT expr`
  late final SqlGreenParser limitClause =
      sqlNode(SqlSyn.limitClause, [
        singlePart(_keyword('limit')),
        singlePart(_keyword('all')),
      ]) |
      sqlNode(SqlSyn.limitClause, [
        singlePart(_keyword('limit')),
        singlePart(expressions.expression),
      ]);

  /// `OFFSET expr`
  late final SqlGreenParser offsetClause = sqlNode(SqlSyn.offsetClause, [
    singlePart(_keyword('offset')),
    singlePart(expressions.expression),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}

const Set<String> _integerTypes = {
  'tinyint',
  'byte',
  'smallint',
  'short',
  'int',
  'integer',
  'bigint',
  'long',
};

/// Spark eagerly evaluates an inline table at parse time. Mirrors that for a
/// string-to-integer cast, which fails when the string is not an integer.
String? _validateInlineCasts(SqlGreen green) {
  for (final child in _greenChildren(green)) {
    if (_greenKind(child) != SqlSyn.inlineRow) continue;
    final reason = _walkInlineCast(child);
    if (reason != null) return reason;
  }
  return null;
}

String? _walkInlineCast(SqlGreen node) {
  if (node is GreenTree<SqlTok, SqlSyn>) {
    if (node.kind == SqlSyn.castExpr) {
      final string = firstOfKind(node.children, SqlSyn.stringLiteral);
      final type = firstOfKind(node.children, SqlSyn.typeName);
      if (string != null && type != null) {
        final typeName = GreenNodeOps.toSource(type).trim().toLowerCase();
        final raw = _firstStringText(string);
        if (_integerTypes.contains(typeName) &&
            raw != null &&
            int.tryParse(decodeStringLiteral(raw)) == null) {
          return 'invalid inline table cast';
        }
      }
    }
    for (final child in node.children) {
      final reason = _walkInlineCast(child);
      if (reason != null) return reason;
    }
  }
  return null;
}

/// Bare names that start a grouping suffix rather than an alias.
const Set<String> _groupingStopWords = {
  'with',
  'grouping',
  'sets',
  'rollup',
  'cube',
};

bool _hasGroupingAnalytics(List<SqlGrouping> groupings) => groupings.any(
  (grouping) =>
      grouping is SqlRollup ||
      grouping is SqlCube ||
      grouping is SqlGroupingSets,
);

/// Wraps [green] in a located failure when [reason] is not null.
Parser<ParseError, SqlGreen> _validated(SqlGreen green, Reason reason) {
  if (reason == null) return succeed<ParseError, SqlGreen>(green);
  return failure<ParseError, SqlGreen>(
    CustomError(reason, Location.zero),
  ).expect(reason);
}

int _inlineRowWidth(GreenTree<SqlTok, SqlSyn> row) {
  var width = 0;
  for (final child in row.children) {
    if (child is GreenTree<SqlTok, SqlSyn> && child.kind != SqlSyn.token) {
      width++;
    }
  }
  return width;
}

int? _aliasWidth(GreenTree<SqlTok, SqlSyn> alias) {
  for (final child in alias.children) {
    if (child is GreenTree<SqlTok, SqlSyn> && child.kind == SqlSyn.columnList) {
      return _identifierCount(child);
    }
  }
  return null;
}

int _identifierCount(SqlGreen green) {
  var count = 0;
  void walk(SqlGreen node) {
    if (node is GreenToken<SqlTok, SqlSyn>) {
      if (node.kind == SqlTok.identifier) count++;
    } else if (node is GreenTree<SqlTok, SqlSyn>) {
      if (node.kind == SqlSyn.identifierName) {
        count++;
        return;
      }
      for (final child in node.children) {
        walk(child);
      }
    }
  }

  walk(green);
  return count;
}

String? _validateCtes(SqlGreen green) {
  final children = childrenOf(green);
  final recursive = hasKeyword(children, 'recursive');
  final seen = <String>{};
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.namedQuery) continue;
    final namedChildren = childrenOf(child);
    if (hasKeyword(namedChildren, 'max') && !recursive) {
      return 'MAX RECURSION LEVEL requires RECURSIVE';
    }
    final name = _cteName(child);
    if (name == null) return 'invalid CTE name';
    if (!seen.add(name.toLowerCase())) {
      return 'duplicate CTE name "$name"';
    }
  }
  return null;
}

String? _cteName(SqlGreen namedQuery) {
  final nameNode = firstOfKind(childrenOf(namedQuery), SqlSyn.identifierName);
  if (nameNode == null) return null;
  final identifier = firstTextOfKind(childrenOf(nameNode), SqlTok.identifier);
  if (identifier != null) return decodeIdentifier(identifier);
  final string = firstTextOfKind(childrenOf(nameNode), SqlTok.string);
  return string == null ? null : decodeIdentifier(decodeStringLiteral(string));
}

bool _containsKeyword(SqlGreen green, String word) {
  if (isKeyword(green, word)) return true;
  if (green is GreenTree<SqlTok, SqlSyn>) {
    for (final child in green.children) {
      if (_containsKeyword(child, word)) return true;
    }
  }
  return false;
}

/// The builder's parse-time checks for `NEAREST BY`.
String? _validateNearestJoin({
  required bool lateral,
  required List<SqlGreen> typeChildren,
  required int k,
}) {
  if (lateral) return 'NEAREST BY does not support LATERAL';
  bool has(String word) => typeChildren.any((child) => isKeyword(child, word));
  if (has('cross') ||
      has('right') ||
      has('full') ||
      has('semi') ||
      has('anti')) {
    return 'NEAREST BY supports INNER and LEFT OUTER joins only';
  }
  if (k < 1 || k > 100000) {
    return 'NEAREST BY count must be between 1 and 100000';
  }
  return null;
}

const double _sampleEpsilon = 1e-6;

bool _sampleFraction(double fraction) =>
    fraction >= -_sampleEpsilon && fraction <= 1 + _sampleEpsilon;

bool _hasWord(List<SqlGreen> nodes, String word) {
  for (final node in nodes) {
    final token = significantToken(node);
    if (token != null &&
        token.kind == SqlTok.keyword &&
        token.text.toLowerCase() == word) {
      return true;
    }
  }
  return false;
}

double? _samplePercentValueOf(SqlGreen method) {
  final children = _greenChildren(method);
  final text = firstTextOfKind(children, SqlTok.number);
  if (text == null) return null;
  final value = double.tryParse(text);
  if (value == null) return null;
  final negative = children.any(
    (child) => significantToken(child)?.kind == SqlTok.minus,
  );
  return negative ? -value : value;
}

List<int> _sampleIntegers(SqlGreen method) {
  final numbers = <int>[];
  for (final child in _greenChildren(method)) {
    if (_greenKind(child) == SqlSyn.integerValue) {
      final text = firstTextOfKind(_greenChildren(child), SqlTok.number);
      final value = text == null ? null : int.tryParse(text);
      if (value != null) numbers.add(value);
      continue;
    }
    final token = significantToken(child);
    if (token == null || token.kind != SqlTok.number) continue;
    final value = int.tryParse(token.text);
    if (value != null) numbers.add(value);
  }
  return numbers;
}

bool _sampleHasParameter(SqlGreen method) {
  for (final child in _greenChildren(method)) {
    if (_greenKind(child) != SqlSyn.integerValue) continue;
    for (final nested in _greenChildren(child)) {
      final kind = _greenKind(nested);
      if (kind == SqlSyn.parameterMarker ||
          kind == SqlSyn.namedParameterMarker) {
        return true;
      }
    }
  }
  return false;
}

SqlSyn? _greenKind(SqlGreen green) =>
    green is GreenTree<SqlTok, SqlSyn> ? green.kind : null;

List<GreenNode<SqlTok, SqlSyn>> _greenChildren(SqlGreen green) =>
    green is GreenTree<SqlTok, SqlSyn>
        ? green.children
        : const <GreenNode<SqlTok, SqlSyn>>[];

String? _firstStringText(SqlGreen green) {
  final token = significantToken(green);
  if (token != null && token.kind == SqlTok.string) return token.text;
  if (green is GreenTree<SqlTok, SqlSyn>) {
    for (final child in green.children) {
      final text = _firstStringText(child);
      if (text != null) return text;
    }
  }
  return null;
}

SqlGreen? _firstGreenOfKind(
  List<GreenNode<SqlTok, SqlSyn>> nodes,
  SqlSyn kind,
) {
  for (final node in nodes) {
    if (_greenKind(node) == kind) return node;
  }
  return null;
}
