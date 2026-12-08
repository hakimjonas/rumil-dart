/// Relation clauses for `FROM`: stream, temporal, changes, watermark,
/// identified-by, and `WITH` options.
///
/// The rules follow the pinned `SqlBaseParser.g4` alternatives
/// `streamRelationPrimary`, `temporalClause`, `changesClause`,
/// `streamChangesClause`, `watermarkClause`, `identifiedByClause`,
/// `optionsClause`, `version`, and `tableFunctionCallWithTrailingClauses`.
/// `optionsClause` is the pinned `WITH options=propertyList`; the existing
/// `OPTIONS (...)` helper on the DDL grammar is a different clause.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'lower.dart';
import 'query.dart';
import 'tokens.dart';

/// The relation clause subset shared by the query grammar.
final class SqlRelationClausesGrammar {
  /// Builds the relation clause grammar on [grammar].
  SqlRelationClausesGrammar(this.grammar);

  /// The statement grammar this relation clause subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  // ---- version ----

  /// `INTEGER_VALUE | stringLit`.
  late final SqlGreenParser version = sqlNode(SqlSyn.version, [
    singlePart(_integerVersion | expressions.stringLitParser),
  ]);

  late final SqlGreenParser _integerVersion = numberToken().flatMap((green) {
    final text = significantText(green) ?? '';
    return RegExp(r'^[0-9]+$').hasMatch(text)
        ? succeed<ParseError, SqlGreen>(green)
        : failure<ParseError, SqlGreen>(
          CustomError('integer version', Location.zero),
        ).expect('integer version');
  });

  // ---- temporalClause ----

  /// `FOR? (SYSTEM_VERSION | VERSION) AS OF version`
  /// or `FOR? (SYSTEM_TIME | TIMESTAMP) AS OF valueExpression`.
  late final SqlGreenParser temporalClause = _temporalVersion | _temporalTime;

  late final SqlGreenParser _temporalVersion = sqlNode(SqlSyn.temporalClause, [
    optionalPart(_keyword('for')),
    singlePart(_keyword('system_version') | _keyword('version')),
    singlePart(_keyword('as')),
    singlePart(_keyword('of')),
    singlePart(version),
  ]);

  late final SqlGreenParser _temporalTime = sqlNode(SqlSyn.temporalClause, [
    optionalPart(_keyword('for')),
    singlePart(_keyword('system_time') | _keyword('timestamp')),
    singlePart(_keyword('as')),
    singlePart(_keyword('of')),
    singlePart(expressions.expression),
  ]);

  // ---- changesClause ----

  /// `CHANGES FROM (SYSTEM_VERSION | VERSION) version (INCLUSIVE | EXCLUSIVE)?
  /// (TO ...)?` or the `SYSTEM_TIME | TIMESTAMP` value-expression form.
  late final SqlGreenParser changesClause = _changesVersion | _changesTime;

  late final SqlGreenParser _changesVersion = sqlNode(SqlSyn.changesClause, [
    singlePart(_keyword('changes')),
    singlePart(_keyword('from')),
    singlePart(_versionKind),
    singlePart(version),
    optionalPart(_boundary),
    optionalListPart(_endVersion),
  ]);

  late final SqlGreenListParser _endVersion = greenSeq([
    singlePart(_keyword('to')),
    singlePart(_versionKind),
    singlePart(version),
    optionalPart(_boundary),
  ]);

  late final SqlGreenParser _changesTime = sqlNode(SqlSyn.changesClause, [
    singlePart(_keyword('changes')),
    singlePart(_keyword('from')),
    singlePart(_timestampKind),
    singlePart(expressions.expression),
    optionalPart(_boundary),
    optionalListPart(_endTime),
  ]);

  late final SqlGreenListParser _endTime = greenSeq([
    singlePart(_keyword('to')),
    singlePart(_timestampKind),
    singlePart(expressions.expression),
    optionalPart(_boundary),
  ]);

  // ---- streamChangesClause ----

  /// `CHANGES (FROM ...)?` in the version or timestamp form, with no end
  /// bound.
  late final SqlGreenParser streamChangesClause =
      _streamChangesVersion | _streamChangesTime;

  late final SqlGreenParser _streamChangesVersion = sqlNode(
    SqlSyn.streamChangesClause,
    [
      singlePart(_keyword('changes')),
      optionalListPart(
        greenSeq([
          singlePart(_keyword('from')),
          singlePart(_versionKind),
          singlePart(version),
          optionalPart(_boundary),
        ]),
      ),
    ],
  );

  late final SqlGreenParser _streamChangesTime = sqlNode(
    SqlSyn.streamChangesClause,
    [
      singlePart(_keyword('changes')),
      optionalListPart(
        greenSeq([
          singlePart(_keyword('from')),
          singlePart(_timestampKind),
          singlePart(expressions.expression),
          optionalPart(_boundary),
        ]),
      ),
    ],
  );

  late final SqlGreenParser _versionKind =
      _keyword('system_version') | _keyword('version');

  late final SqlGreenParser _timestampKind =
      _keyword('system_time') | _keyword('timestamp');

  late final SqlGreenParser _boundary =
      _keyword('inclusive') | _keyword('exclusive');

  // ---- watermarkClause ----

  /// `WATERMARK namedExpression DELAY OF interval`.
  late final SqlGreenParser watermarkClause = sqlNode(SqlSyn.watermarkClause, [
    singlePart(_keyword('watermark')),
    singlePart(_watermarkNamedExpression),
    singlePart(_keyword('delay')),
    singlePart(_keyword('of')),
    singlePart(_interval),
  ]);

  /// A `namedExpression` whose bare alias stops at `DELAY`, so the clause
  /// keyword is not read as an alias.
  late final SqlGreenParser _watermarkNamedExpression = sqlNode(
    SqlSyn.namedExpression,
    [singlePart(expressions.expression), optionalPart(_watermarkAlias)],
  );

  late final SqlGreenParser _watermarkAlias =
      expressions.asAliasParser |
      sqlNode(SqlSyn.alias, [singlePart(_watermarkBareAlias)]);

  late final SqlGreenParser _watermarkBareAlias = expressions.aliasNameParser
      .flatMap((green) {
        final text = significantText(green)?.toLowerCase();
        if (text == 'delay' || text == 'of') {
          return failure<ParseError, SqlGreen>(
            CustomError('watermark alias', Location.zero),
          );
        }
        return succeed<ParseError, SqlGreen>(green);
      });

  /// The existing `INTERVAL ...` literal, not a general expression.
  late final SqlGreenParser _interval = expressions.expression.flatMap(
    (green) =>
        syntaxKindOf(green) == SqlSyn.intervalLiteral
            ? succeed<ParseError, SqlGreen>(green)
            : failure<ParseError, SqlGreen>(
              CustomError('interval', Location.zero),
            ).expect('interval'),
  );

  // ---- identifiedByClause ----

  /// `IDENTIFIED BY errorCapturingIdentifier`.
  late final SqlGreenParser identifiedByClause =
      sqlNode(SqlSyn.identifiedByClause, [
        singlePart(_keyword('identified')),
        singlePart(_keyword('by')),
        singlePart(expressions.identifierNameParser),
      ]);

  // ---- optionsClause ----

  /// `WITH options=propertyList`. This is not the DDL `OPTIONS (...)` clause.
  late final SqlGreenParser optionsClause = sqlNode(SqlSyn.relationOptions, [
    singlePart(_keyword('with')),
    singlePart(grammar.propertyListParser),
  ]);

  // ---- tableFunctionCallWithTrailingClauses ----

  /// `tableFunctionCall identifiedByClause? watermarkClause? tableAlias`.
  late final SqlGreenParser tableFunctionCallWithTrailingClauses =
      sqlNode(SqlSyn.tableFunction, [
        singlePart(grammar.tableFunctionCall),
        optionalPart(identifiedByClause),
        optionalPart(watermarkClause),
        optionalPart(grammar.tableAliasParser),
      ]);

  // ---- streamRelationPrimary ----

  /// Tokens that can follow a `relationPrimary` in the pinned grammar.
  ///
  /// This is a lookahead over the next significant token; it consumes nothing.
  /// It covers the from-list comma, the join keywords and criteria, the
  /// relation extensions, the query clauses, the set operators, the FROM-first
  /// body heads, the multi-insert head, the pipe operators, `)`, `;`, and end
  /// of input.
  late final Parser<ParseError, void> relationFollow =
      _followWords(const [
        'join',
        'inner',
        'cross',
        'left',
        'right',
        'full',
        'semi',
        'anti',
        'natural',
        'on',
        'using',
        'lateral',
        'pivot',
        'unpivot',
        'where',
        'group',
        'having',
        'qualify',
        'window',
        'order',
        'cluster',
        'distribute',
        'sort',
        'limit',
        'offset',
        'union',
        'except',
        'intersect',
        'minus',
        'select',
        'map',
        'reduce',
        'insert',
      ]) |
      _followSymbols(const [',', ')', ';', '|>', '|']) |
      eofToken().lookAhead;

  Parser<ParseError, void> _followWords(List<String> words) {
    Parser<ParseError, void>? choice;
    for (final word in words) {
      final branch = _keyword(word).lookAhead;
      choice = choice == null ? branch : choice | branch;
    }
    return choice!;
  }

  Parser<ParseError, void> _followSymbols(List<String> symbols) {
    Parser<ParseError, void>? choice;
    for (final symbol in symbols) {
      final branch = symbolToken(symbol).lookAhead;
      choice = choice == null ? branch : choice | branch;
    }
    return choice!;
  }

  /// The four pinned `STREAM` alternatives.
  ///
  /// The stream branch keeps its parse only when the next token can follow a
  /// relation. Otherwise it fails and the changelog and table alternatives run.
  late final SqlGreenParser streamRelationPrimary = (_streamParenthesizedName |
          _streamParenthesizedFunction |
          _streamFunction |
          _streamName)
      .flatMap((green) => relationFollow.map((_) => green));

  /// A stream source name. The pinned `multipartIdentifier` is permissive:
  /// the strict-non-reserved words are valid parts.
  ///
  /// Two continuations need the table alternative instead:
  /// the FROM-first body heads (`SELECT`, `MAP`, `REDUCE`), and a strict-word
  /// source followed by an alias and then `ON`/`USING`. A strict-word source
  /// followed by an alias and no join criterion keeps the stream reading, so
  /// `STREAM JOIN t` is the stream of `JOIN` aliased `t`.
  late final SqlGreenParser _streamSourceName = expressions.qualifiedNameParser
      .flatMap((name) {
        if (_isFromStatementHead(name)) {
          return _streamContinuation.map((_) => name);
        }
        if (!_isSinglePartStrictName(name)) {
          return succeed<ParseError, SqlGreen>(name);
        }
        return _joinCriteriaAfterAlias.flatMap((hasCriteria) {
          if (hasCriteria) {
            return failure<ParseError, SqlGreen>(
              CustomError('stream name', Location.zero),
            ).expect('stream name');
          }
          return _aliasAhead.flatMap(
            (hasAlias) =>
                hasAlias
                    ? succeed<ParseError, SqlGreen>(name)
                    : _streamContinuation.map((_) => name),
          );
        });
      });

  bool _isFromStatementHead(SqlGreen name) {
    final parts =
        childrenOf(name)
            .where((child) => syntaxKindOf(child) == SqlSyn.identifierName)
            .toList();
    if (parts.length != 1) return false;
    final raw = firstTextOfKind(childrenOf(parts.first), SqlTok.identifier);
    if (raw == null || raw.startsWith('`')) return false;
    return switch (raw.toLowerCase()) {
      'select' || 'map' || 'reduce' => true,
      _ => false,
    };
  }

  bool _isSinglePartStrictName(SqlGreen name) {
    final parts =
        childrenOf(name)
            .where((child) => syntaxKindOf(child) == SqlSyn.identifierName)
            .toList();
    if (parts.length != 1) return false;
    final raw = firstTextOfKind(childrenOf(parts.first), SqlTok.identifier);
    if (raw == null || raw.startsWith('`')) return false;
    final lower = raw.toLowerCase();
    return strictNonReservedWords.contains(lower) || lower == 'minus';
  }

  /// Whether the next tokens are a table alias followed by `ON` or `USING`.
  late final Parser<ParseError, bool> _joinCriteriaAfterAlias =
      grammar.tableAliasParser
          .thenSkip(_keyword('on') | _keyword('using'))
          .lookAhead
          .map((_) => true) |
      succeed(false);

  /// Whether a table alias follows.
  late final Parser<ParseError, bool> _aliasAhead =
      grammar.tableAliasParser.lookAhead.map((_) => true) | succeed(false);

  /// The tokens that keep a strict-word stream source when no alias or join
  /// criterion decides it.
  late final Parser<ParseError, bool> _streamContinuation =
      eofToken().lookAhead.map((_) => true) |
      _keyword('as').lookAhead.map((_) => true) |
      _keyword('changes').lookAhead.map((_) => true) |
      _keyword('with').lookAhead.map((_) => true) |
      _keyword('identified').lookAhead.map((_) => true) |
      _keyword('watermark').lookAhead.map((_) => true) |
      _followWords(const [
        'where',
        'group',
        'having',
        'qualify',
        'window',
        'order',
        'cluster',
        'distribute',
        'sort',
        'limit',
        'offset',
        'lateral',
        'pivot',
        'unpivot',
      ]).map((_) => true) |
      _followSymbols(const [',', ')', ';', '|>', '|']).map((_) => true);

  /// `STREAM multipartIdentifier streamChangesClause? optionsClause?`
  /// `identifiedByClause? watermarkClause? tableAlias`.
  late final SqlGreenParser _streamName = sqlNode(SqlSyn.streamRelation, [
    singlePart(_keyword('stream')),
    singlePart(_streamSourceName),
    optionalPart(streamChangesClause),
    optionalPart(optionsClause),
    optionalPart(identifiedByClause),
    optionalPart(watermarkClause),
    optionalPart(grammar.tableAliasParser),
  ]);

  /// `STREAM (multipartIdentifier) optionsClause? identifiedByClause?`
  /// `watermarkClause? tableAlias`.
  late final SqlGreenParser _streamParenthesizedName =
      sqlNode(SqlSyn.streamRelation, [
        singlePart(_keyword('stream')),
        singlePart(symbolToken('(')),
        singlePart(_streamSourceName),
        singlePart(symbolToken(')')),
        optionalPart(optionsClause),
        optionalPart(identifiedByClause),
        optionalPart(watermarkClause),
        optionalPart(grammar.tableAliasParser),
      ]);

  /// `STREAM tableFunctionCallWithTrailingClauses`.
  late final SqlGreenParser _streamFunction = sqlNode(SqlSyn.streamRelation, [
    singlePart(_keyword('stream')),
    singlePart(tableFunctionCallWithTrailingClauses),
  ]);

  /// `STREAM (tableFunctionCall) identifiedByClause? watermarkClause?`
  /// `tableAlias`.
  late final SqlGreenParser _streamParenthesizedFunction =
      sqlNode(SqlSyn.streamRelation, [
        singlePart(_keyword('stream')),
        singlePart(symbolToken('(')),
        singlePart(grammar.tableFunctionCall),
        singlePart(symbolToken(')')),
        optionalPart(identifiedByClause),
        optionalPart(watermarkClause),
        optionalPart(grammar.tableAliasParser),
      ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
