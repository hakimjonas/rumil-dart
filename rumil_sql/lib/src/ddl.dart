/// DDL grammar for the `CREATE TABLE` / `CREATE VIEW` foundation.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The DDL statement subset that reuses the query and type grammars.
final class SqlDdlGrammar {
  /// Builds the DDL grammar on [grammar]'s expression and query parsers.
  SqlDdlGrammar(this.grammar);

  /// The statement grammar this DDL subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// `CREATE TABLE ...` or `CREATE [OR REPLACE] ... VIEW ...`.
  ///
  /// Both forms share the query and type parsers of [grammar].
  late final SqlGreenParser statement = sqlNode(SqlSyn.ddl, [
    singlePart(createTable | createView),
  ]);

  /// `CREATE TABLE [IF NOT EXISTS] name [(columns)] [USING provider]
  /// [COMMENT '...'] [LOCATION '...'] [TBLPROPERTIES (...)] [AS query]`.
  late final SqlGreenParser createTable = sqlNode(SqlSyn.createTable, [
    singlePart(_keyword('create')),
    singlePart(_keyword('table')),
    optionalListPart(_ifNotExists),
    singlePart(expressions.qualifiedNameParser),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(expressions.tableColumnListParser),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('using')),
        singlePart(
          sqlNode(SqlSyn.tableProvider, [
            singlePart(expressions.qualifiedNameParser),
          ]),
        ),
      ]),
    ),
    optionalPart(commentSpec),
    optionalPart(locationSpec),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('tblproperties')),
        singlePart(grammar.propertyListParser),
      ]),
    ),
    optionalListPart(
      greenSeq([optionalPart(_keyword('as')), singlePart(grammar.query)]),
    ),
  ]);

  /// `CREATE [OR REPLACE] [GLOBAL] [TEMPORARY] VIEW [IF NOT EXISTS] name
  /// [(columns)] [COMMENT '...'] AS query`.
  late final SqlGreenParser createView = sqlNode(SqlSyn.createView, [
    singlePart(_keyword('create')),
    optionalListPart(
      greenSeq([singlePart(_keyword('or')), singlePart(_keyword('replace'))]),
    ),
    optionalPart(_keyword('global')),
    optionalPart(_keyword('temporary')),
    singlePart(_keyword('view')),
    optionalListPart(_ifNotExists),
    singlePart(expressions.qualifiedNameParser),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(_viewColumn),
        manyParts(pairParts(symbolToken(','), _viewColumn)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
    optionalPart(commentSpec),
    singlePart(_keyword('as')),
    singlePart(grammar.query),
  ]);

  late final SqlGreenListParser _ifNotExists = greenSeq([
    singlePart(_keyword('if')),
    singlePart(_keyword('not')),
    singlePart(_keyword('exists')),
  ]);

  /// One view column: a name and an optional `COMMENT`.
  late final SqlGreenParser _viewColumn = sqlNode(SqlSyn.viewColumn, [
    singlePart(expressions.identifierNameParser),
    optionalPart(commentSpec),
  ]);

  /// `COMMENT '...'`.
  late final SqlGreenParser commentSpec = sqlNode(SqlSyn.commentSpec, [
    singlePart(_keyword('comment')),
    singlePart(stringToken()),
  ]);

  /// `LOCATION '...'`.
  late final SqlGreenParser locationSpec = sqlNode(SqlSyn.locationSpec, [
    singlePart(_keyword('location')),
    singlePart(stringToken()),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
