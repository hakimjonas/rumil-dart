/// DML grammar for the `INSERT`, `DELETE`, `UPDATE`, and `MERGE` families.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The DML subset: the single insert plus `DELETE`, `UPDATE`, and `MERGE`.
final class SqlDmlGrammar {
  /// Builds the DML grammar on [grammar]'s name, partition, and query parsers.
  SqlDmlGrammar(this.grammar);

  /// The statement grammar this DML subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// One DML statement.
  late final SqlGreenParser statement =
      _multiInsert |
      _insertReplace |
      _insertDirectory |
      _insert |
      _delete |
      _update |
      _merge;

  /// `[WITH ctes] FROM relation (INSERT INTO ... SELECT ...)+`.
  ///
  /// The FROM-first query keeps its own alternative in the query grammar; this
  /// rule requires at least one `INSERT` branch, so it only matches the
  /// multi-insert form.
  late final SqlGreenParser _multiInsert = sqlNode(SqlSyn.multiInsert, [
    optionalPart(grammar.ctes),
    singlePart(grammar.fromClause),
    singlePart(_multiInsertBody),
    manyParts(singlePart(_multiInsertBody)),
  ]);

  /// `INSERT INTO [TABLE] name [PARTITION (...)] [IF NOT EXISTS]`
  /// `[(BY NAME) | (column, ...)] fromStatementBody`.
  ///
  /// The head repeats the single-insert head because the branch body is the
  /// `fromStatementBody` rule rather than a full query. `INSERT OVERWRITE` in
  /// a branch is outside this increment.
  late final SqlGreenParser _multiInsertBody = sqlNode(SqlSyn.multiInsertBody, [
    singlePart(_keyword('insert')),
    singlePart(_keyword('into')),
    optionalPart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.ddl.partitionSpec),
    optionalListPart(_ifNotExists),
    optionalPart(byName | grammar.columnList),
    singlePart(grammar.fromStatementBody),
  ]);

  /// `[WITH ctes] INSERT INTO|OVERWRITE [TABLE] name [WITH (...)]`
  /// `[PARTITION (...)] [IF NOT EXISTS] [(BY NAME) | (column, ...)]`
  /// `(VALUES ... | query)`, with an optional `WITH SCHEMA EVOLUTION` head.
  late final SqlGreenParser _insert = sqlNode(SqlSyn.dml, [
    optionalPart(grammar.ctes),
    singlePart(_keyword('insert')),
    optionalPart(_schemaEvolution),
    singlePart(_keyword('overwrite') | _keyword('into')),
    optionalPart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.relationClauses.optionsClause),
    optionalPart(grammar.ddl.partitionSpec),
    optionalListPart(_ifNotExists),
    optionalPart(byName | grammar.columnList),
    singlePart(grammar.query),
  ]);

  /// `WITH SCHEMA EVOLUTION`.
  late final SqlGreenParser _schemaEvolution = sqlNode(SqlSyn.schemaEvolution, [
    singlePart(_keyword('with')),
    singlePart(_keyword('schema')),
    singlePart(_keyword('evolution')),
  ]);

  /// `INSERT INTO name [alias] [WITH (...)] [BY NAME] REPLACE ... query`.
  late final SqlGreenParser _insertReplace = sqlNode(SqlSyn.dml, [
    optionalPart(grammar.ctes),
    singlePart(_keyword('insert')),
    optionalPart(_schemaEvolution),
    singlePart(_keyword('into')),
    optionalPart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.tableAliasStoppingAt(const {'replace', 'by', 'with'})),
    optionalPart(grammar.relationClauses.optionsClause),
    optionalPart(byName),
    singlePart(_keyword('replace')),
    singlePart(sqlNode(SqlSyn.insertReplace, [singlePart(_insertReplaceTail)])),
    singlePart(grammar.query),
  ]);

  /// `WHERE|ON condition` or `USING (column, ...)` after `REPLACE`.
  late final SqlGreenParser _insertReplaceTail =
      sqlNode(SqlSyn.insertReplaceCondition, [
        singlePart(_keyword('where') | _keyword('on')),
        singlePart(expressions.expression),
      ]) |
      sqlNode(SqlSyn.insertReplaceUsing, [
        singlePart(_keyword('using')),
        singlePart(grammar.columnList),
      ]);

  /// `INSERT OVERWRITE [LOCAL] DIRECTORY ...`, the Hive-directory and
  /// table-provider alternatives.
  late final SqlGreenParser _insertDirectory =
      _insertDirectoryHive | _insertDirectoryProvider;

  /// `INSERT OVERWRITE [LOCAL] DIRECTORY 'path' [ROW FORMAT ...]`
  /// `[STORED AS|BY ...] query`.
  late final SqlGreenParser _insertDirectoryHive =
      sqlNode(SqlSyn.insertDirectory, [
        optionalPart(grammar.ctes),
        singlePart(_keyword('insert')),
        singlePart(_keyword('overwrite')),
        optionalPart(_keyword('local')),
        singlePart(_keyword('directory')),
        singlePart(stringToken()),
        optionalPart(grammar.rowFormat),
        optionalPart(_createFileFormat),
        singlePart(grammar.query),
      ]);

  /// `INSERT OVERWRITE [LOCAL] DIRECTORY ['path'] USING provider`
  /// `[OPTIONS (...)] query`.
  late final SqlGreenParser _insertDirectoryProvider = sqlNode(
    SqlSyn.insertDirectory,
    [
      optionalPart(grammar.ctes),
      singlePart(_keyword('insert')),
      singlePart(_keyword('overwrite')),
      optionalPart(_keyword('local')),
      singlePart(_keyword('directory')),
      optionalListPart(greenSeq([singlePart(stringToken())])),
      singlePart(_tableProvider),
      optionalPart(_optionsValues),
      singlePart(grammar.query),
    ],
  );

  /// `USING provider`.
  late final SqlGreenParser _tableProvider = sqlNode(SqlSyn.tableProvider, [
    singlePart(_keyword('using')),
    singlePart(grammar.ddl.objectName),
  ]);

  /// `OPTIONS (property, ...)`.
  late final SqlGreenParser _optionsValues = sqlNode(SqlSyn.optionsValues, [
    singlePart(_keyword('options')),
    singlePart(grammar.propertyListParser),
  ]);

  /// `STORED AS fileFormat` or `STORED BY storageHandler`.
  late final SqlGreenParser _createFileFormat =
      sqlNode(SqlSyn.createFileFormat, [
        singlePart(_keyword('stored')),
        singlePart(_keyword('as')),
        singlePart(_fileFormat),
      ]) |
      sqlNode(SqlSyn.createFileFormat, [
        singlePart(_keyword('stored')),
        singlePart(_keyword('by')),
        singlePart(_storageHandler),
      ]);

  /// `INPUTFORMAT '...' OUTPUTFORMAT '...'` or a generic format name.
  late final SqlGreenParser _fileFormat =
      sqlNode(SqlSyn.fileFormat, [
        singlePart(_keyword('inputformat')),
        singlePart(stringToken()),
        singlePart(_keyword('outputformat')),
        singlePart(stringToken()),
      ]) |
      sqlNode(SqlSyn.fileFormat, [
        singlePart(expressions.simpleIdentifierParser),
      ]);

  /// `'handler' [WITH SERDEPROPERTIES (...)]`.
  late final SqlGreenParser _storageHandler = sqlNode(SqlSyn.storageHandler, [
    singlePart(stringToken()),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('with')),
        singlePart(_keyword('serdeproperties')),
        singlePart(grammar.propertyListParser),
      ]),
    ),
  ]);

  /// `DELETE FROM name [WHERE expression]`.
  ///
  /// The pinned `tableAlias` after the target is optional; `WHERE` ends an
  /// implicit alias, so `DELETE FROM t WHERE ...` reads no alias.
  late final SqlGreenParser _delete = sqlNode(SqlSyn.deleteFromTable, [
    singlePart(_keyword('delete')),
    singlePart(_keyword('from')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.tableAliasParser),
    optionalPart(grammar.whereClause),
  ]);

  /// `UPDATE name [alias] SET col = expression, ... [WHERE expression]`.
  ///
  /// `SET` is a `nonReserved` word, so the shared implicit-alias rule would
  /// read it as the alias; the update target uses [SqlGrammar.tableAliasStoppingAt]
  /// with `SET` excluded.
  late final SqlGreenParser _update = sqlNode(SqlSyn.updateTable, [
    singlePart(_keyword('update')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.tableAliasStoppingAt(const {'set'})),
    singlePart(_keyword('set')),
    singlePart(_assignmentList),
    optionalPart(grammar.whereClause),
  ]);

  /// `SET` has no part of its own: the pinned `setClause` is `SET
  /// assignmentList`, and the keyword is written directly on [_update].
  late final SqlGreenParser _assignmentList = sqlNode(SqlSyn.assignmentList, [
    singlePart(_assignment),
    manyParts(pairParts(symbolToken(','), _assignment)),
  ]);

  late final SqlGreenParser _assignment = sqlNode(SqlSyn.assignment, [
    singlePart(grammar.ddl.objectName),
    singlePart(symbolToken('=')),
    singlePart(expressions.expression),
  ]);

  /// `MERGE INTO target [AS alias] USING source [AS alias] ON condition
  /// WHEN ...`.
  late final SqlGreenParser _merge = sqlNode(SqlSyn.mergeIntoTable, [
    singlePart(_keyword('merge')),
    singlePart(_keyword('into')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.tableAliasParser),
    singlePart(_keyword('using')),
    singlePart(_mergeSource),
    optionalPart(grammar.tableAliasParser),
    singlePart(_mergeOn),
    manyParts(singlePart(_mergeMatchedClause)),
    manyParts(singlePart(_mergeNotMatchedClause)),
    manyParts(singlePart(_mergeNotMatchedBySourceClause)),
  ]);

  /// A source name or a parenthesized query.
  late final SqlGreenParser _mergeSource =
      sqlNode(SqlSyn.mergeSource, [singlePart(grammar.ddl.objectName)]) |
      sqlNode(SqlSyn.mergeSource, [
        singlePart(symbolToken('(')),
        singlePart(grammar.query),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  late final SqlGreenParser _mergeOn = sqlNode(SqlSyn.mergeOn, [
    singlePart(_keyword('on')),
    singlePart(expressions.expression),
  ]);

  /// `WHEN MATCHED [AND expression] THEN action`.
  late final SqlGreenParser _mergeMatchedClause =
      sqlNode(SqlSyn.mergeMatchedClause, [
        singlePart(_keyword('when')),
        singlePart(_keyword('matched')),
        optionalListPart(_mergeCondition),
        singlePart(_keyword('then')),
        singlePart(_mergeMatchedAction),
      ]);

  /// `WHEN NOT MATCHED [AND expression] THEN action`.
  late final SqlGreenParser _mergeNotMatchedClause =
      sqlNode(SqlSyn.mergeNotMatchedClause, [
        singlePart(_keyword('when')),
        singlePart(_keyword('not')),
        singlePart(_keyword('matched')),
        optionalListPart(_mergeCondition),
        singlePart(_keyword('then')),
        singlePart(_mergeNotMatchedAction),
      ]);

  /// `WHEN NOT MATCHED BY SOURCE [AND expression] THEN action`.
  late final SqlGreenParser _mergeNotMatchedBySourceClause =
      sqlNode(SqlSyn.mergeNotMatchedBySourceClause, [
        singlePart(_keyword('when')),
        singlePart(_keyword('not')),
        singlePart(_keyword('matched')),
        singlePart(_keyword('by')),
        singlePart(_keyword('source')),
        optionalListPart(_mergeCondition),
        singlePart(_keyword('then')),
        singlePart(_mergeBySourceAction),
      ]);

  /// `DELETE` or `UPDATE SET col = expression, ...` for a by-source clause.
  late final SqlGreenParser _mergeBySourceAction =
      sqlNode(SqlSyn.mergeAction, [singlePart(_keyword('delete'))]) |
      sqlNode(SqlSyn.mergeAction, [
        singlePart(_keyword('update')),
        singlePart(_keyword('set')),
        singlePart(_assignmentList),
      ]);

  late final SqlGreenListParser _mergeCondition = greenSeq([
    singlePart(_keyword('and')),
    singlePart(expressions.expression),
  ]);

  /// `DELETE`, `UPDATE SET *`, or `UPDATE SET col = expression, ...`.
  late final SqlGreenParser _mergeMatchedAction =
      sqlNode(SqlSyn.mergeAction, [singlePart(_keyword('delete'))]) |
      sqlNode(SqlSyn.mergeAction, [
        singlePart(_keyword('update')),
        singlePart(_keyword('set')),
        singlePart(symbolToken('*')),
      ]) |
      sqlNode(SqlSyn.mergeAction, [
        singlePart(_keyword('update')),
        singlePart(_keyword('set')),
        singlePart(_assignmentList),
      ]);

  /// `INSERT *` or `INSERT (col, ...) VALUES (...)`.
  late final SqlGreenParser _mergeNotMatchedAction =
      sqlNode(SqlSyn.mergeAction, [
        singlePart(_keyword('insert')),
        singlePart(symbolToken('*')),
      ]) |
      sqlNode(SqlSyn.mergeAction, [
        singlePart(_keyword('insert')),
        singlePart(symbolToken('(')),
        singlePart(_mergeInsertColumns),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        singlePart(_keyword('values')),
        singlePart(symbolToken('(')),
        singlePart(expressions.expression),
        manyParts(pairParts(symbolToken(','), expressions.expression)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  late final SqlGreenParser _mergeInsertColumns =
      sqlNode(SqlSyn.mergeInsertColumns, [
        singlePart(grammar.ddl.objectName),
        manyParts(pairParts(symbolToken(','), grammar.ddl.objectName)),
      ]);

  /// `BY NAME` on an `INSERT`.
  late final SqlGreenParser byName = sqlNode(SqlSyn.byName, [
    singlePart(_keyword('by')),
    singlePart(_keyword('name')),
  ]);

  late final SqlGreenListParser _ifNotExists = greenSeq([
    singlePart(_keyword('if')),
    singlePart(_keyword('not')),
    singlePart(_keyword('exists')),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
