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

  /// `CREATE TABLE ...`, `REPLACE TABLE ...`, or `CREATE [OR REPLACE] ... VIEW
  /// ...`.
  ///
  /// All forms share the query and type parsers of [grammar].
  late final SqlGreenParser statement = sqlNode(SqlSyn.ddl, [
    singlePart(
      createTableLike |
          replaceTable |
          createTable |
          createView |
          createTempView |
          createSchema |
          drop |
          createFunction |
          alter,
    ),
  ]);

  /// `CREATE TABLE [IF NOT EXISTS] name` followed by the table definition.
  late final SqlGreenParser createTable = sqlNode(SqlSyn.createTable, [
    singlePart(_keyword('create')),
    singlePart(_keyword('table')),
    optionalListPart(_ifNotExists),
    singlePart(_objectName),
    ..._tableDefinitionParts,
  ]);

  /// `REPLACE TABLE name` followed by the same table definition.
  ///
  /// The pinned `(CREATE OR)? REPLACE TABLE` header also allows
  /// `CREATE OR REPLACE TABLE`; that spelling is outside this increment.
  late final SqlGreenParser replaceTable = sqlNode(SqlSyn.createTable, [
    singlePart(_keyword('replace')),
    singlePart(_keyword('table')),
    singlePart(_objectName),
    ..._tableDefinitionParts,
  ]);

  /// `[(columns)] [USING provider] [COMMENT '...']`
  /// `[DEFAULT COLLATION name] [LOCATION '...'] [TBLPROPERTIES (...)]`
  /// `[AS query]`.
  ///
  /// The clauses keep the fixed order the `CREATE TABLE` subset accepts; the
  /// pinned free-order `createTableClauses*` loop is not implemented.
  late final List<Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>>>
  _tableDefinitionParts = [
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(_tableColumnList),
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
    optionalListPart(singlePart(optionsClause)),
    optionalListPart(singlePart(partitionBy)),
    optionalListPart(singlePart(bucketSpec)),
    optionalPart(commentSpec),
    optionalPart(collationSpec),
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
  ];

  /// One `CREATE TABLE` column: `name type option*`.
  ///
  /// The trivia before the type is consumed here so the type validator sees
  /// the type text without a leading comment.
  late final SqlGreenParser _tableColumn = sqlNode(SqlSyn.colType, [
    singlePart(expressions.identifierNameParser),
    optionalListPart(triviaRun),
    singlePart(expressions.typeNameParser),
    manyParts(_tableColumnOption),
  ]);

  late final SqlGreenListParser _tableColumnOption =
      greenSeq([singlePart(_keyword('not')), singlePart(_keyword('null'))]) |
      greenSeq([singlePart(columnDefault)]) |
      greenSeq([singlePart(commentSpec)]);

  /// `DEFAULT expression` on a table column.
  late final SqlGreenParser columnDefault = sqlNode(SqlSyn.columnDefault, [
    singlePart(_keyword('default')),
    singlePart(expressions.expression),
  ]);

  late final SqlGreenParser _tableColumnList = sqlNode(SqlSyn.colTypeList, [
    singlePart(_tableColumn),
    manyParts(pairParts(symbolToken(','), _tableColumn)),
  ]);

  /// `CREATE TABLE [IF NOT EXISTS] name LIKE source [USING provider]`
  /// `[LOCATION '...'] [TBLPROPERTIES (...)]`.
  late final SqlGreenParser createTableLike = sqlNode(SqlSyn.createTableLike, [
    singlePart(_keyword('create')),
    singlePart(_keyword('table')),
    optionalListPart(_ifNotExists),
    singlePart(_objectName),
    singlePart(_keyword('like')),
    singlePart(_objectName),
    manyParts(singlePart(_likeClause)),
  ]);

  late final SqlGreenParser _likeClause =
      _tableProvider |
      locationSpec |
      sqlNode(SqlSyn.tblProperties, [
        singlePart(_keyword('tblproperties')),
        singlePart(grammar.propertyListParser),
      ]);

  late final SqlGreenParser _tableProvider = sqlNode(SqlSyn.tableProvider, [
    singlePart(_keyword('using')),
    singlePart(expressions.qualifiedNameParser),
  ]);

  /// `CREATE [OR REPLACE] [GLOBAL TEMPORARY] VIEW [IF NOT EXISTS] name
  /// [(columns)] [COMMENT '...'] [WITH SCHEMA ...]
  /// [DEFAULT COLLATION name] [TBLPROPERTIES (...)] AS query`.
  late final SqlGreenParser createView = sqlNode(SqlSyn.createView, [
    singlePart(_keyword('create')),
    optionalListPart(
      greenSeq([singlePart(_keyword('or')), singlePart(_keyword('replace'))]),
    ),
    optionalListPart(
      greenSeq([optionalPart(_keyword('global')), singlePart(_temporary)]),
    ),
    singlePart(_keyword('view')),
    optionalListPart(_ifNotExists),
    singlePart(_objectName),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(_viewColumn),
        manyParts(pairParts(symbolToken(','), _viewColumn)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
    manyParts(singlePart(_viewClause)),
    singlePart(_keyword('as')),
    singlePart(grammar.query),
  ]).flatMap(_validatedCreateView);

  /// A temporary view name is unqualified, so a dotted name is rejected.
  Parser<ParseError, SqlGreen> _validatedCreateView(SqlGreen green) {
    final children = _childrenOf(green);
    final temporary = children.any((child) {
      final word = significantText(child)?.toLowerCase();
      return word == 'temporary' || word == 'temp';
    });
    if (!temporary) return succeed<ParseError, SqlGreen>(green);
    for (final child in children) {
      if (child is! GreenTree<SqlTok, SqlSyn>) continue;
      if (child.kind == SqlSyn.identifierLiteName &&
          GreenNodeOps.toSource(child).contains('.')) {
        return failure<ParseError, SqlGreen>(
          CustomError('temporary view name', Location.zero),
        );
      }
      if (child.kind == SqlSyn.qualifiedName &&
          child.children
                  .where(
                    (part) =>
                        part is GreenTree<SqlTok, SqlSyn> &&
                        part.kind == SqlSyn.identifierName,
                  )
                  .length >
              1) {
        return failure<ParseError, SqlGreen>(
          CustomError('temporary view name', Location.zero),
        );
      }
    }
    return succeed<ParseError, SqlGreen>(green);
  }

  /// `CREATE SCHEMA|DATABASE [IF NOT EXISTS] name [COMMENT '...']
  /// [LOCATION '...'] [DEFAULT COLLATION name]
  /// [WITH (DBPROPERTIES | PROPERTIES) (...)]`.
  ///
  /// The pinned grammar repeats the trailing clause group in any order; the
  /// AST keeps the first `COMMENT`, `LOCATION`, and `DEFAULT COLLATION` and
  /// every property entry.
  late final SqlGreenParser createSchema = sqlNode(SqlSyn.createSchema, [
    singlePart(_keyword('create')),
    singlePart(_keyword('database') | _keyword('schema')),
    optionalListPart(_ifNotExists),
    singlePart(_objectName),
    manyParts(singlePart(_namespaceClause)),
  ]);

  late final SqlGreenParser _namespaceClause =
      commentSpec | locationSpec | collationSpec | _namespaceProperties;

  late final SqlGreenParser _namespaceProperties =
      sqlNode(SqlSyn.namespaceProperties, [
        singlePart(_keyword('with')),
        singlePart(_keyword('dbproperties') | _keyword('properties')),
        singlePart(grammar.propertyListParser),
      ]);

  /// `CREATE [OR REPLACE] [GLOBAL] TEMPORARY VIEW name [(colTypeList)]`
  /// `USING provider [OPTIONS (...)]`.
  ///
  /// The datasource temporary view. It has no query body.
  late final SqlGreenParser createTempView = sqlNode(SqlSyn.createTempView, [
    singlePart(_keyword('create')),
    optionalListPart(
      greenSeq([singlePart(_keyword('or')), singlePart(_keyword('replace'))]),
    ),
    optionalPart(_keyword('global')),
    singlePart(_temporary),
    singlePart(_keyword('view')),
    singlePart(_objectName),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        singlePart(expressions.colTypeListParser),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
    singlePart(_tableProvider),
    optionalListPart(singlePart(optionsClause)),
  ]);

  /// One view clause. The grammar allows these in any order before `AS`.
  late final SqlGreenParser _viewClause =
      commentSpec | schemaBinding | collationSpec | _tblProperties;

  /// `WITH SCHEMA (BINDING | COMPENSATION | EVOLUTION | TYPE EVOLUTION)`.
  late final SqlGreenParser schemaBinding = sqlNode(SqlSyn.schemaBinding, [
    singlePart(_keyword('with')),
    singlePart(_keyword('schema')),
    _viewSchemaMode,
  ]);

  late final SqlGreenListParser _viewSchemaMode =
      greenSeq([singlePart(_keyword('binding'))]) |
      greenSeq([singlePart(_keyword('compensation'))]) |
      greenSeq([singlePart(_keyword('evolution'))]) |
      greenSeq([
        singlePart(_keyword('type')),
        singlePart(_keyword('evolution')),
      ]);

  /// `DEFAULT COLLATION name`.
  late final SqlGreenParser collationSpec = sqlNode(SqlSyn.collationSpec, [
    singlePart(_keyword('default')),
    singlePart(_keyword('collation')),
    singlePart(expressions.identifierNameParser),
  ]);

  /// `TBLPROPERTIES (...)`.
  late final SqlGreenParser _tblProperties = sqlNode(SqlSyn.tblProperties, [
    singlePart(_keyword('tblproperties')),
    singlePart(grammar.propertyListParser),
  ]);

  /// `CREATE [OR REPLACE] [TEMPORARY] FUNCTION ...`, either the `AS 'class'`
  /// form or the SQL UDF form.
  late final SqlGreenParser createFunction = _functionClass | _functionUdf;

  List<Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>>> get _functionHead =>
      [
        singlePart(_keyword('create')),
        optionalListPart(
          greenSeq([
            singlePart(_keyword('or')),
            singlePart(_keyword('replace')),
          ]),
        ),
        optionalPart(_temporary),
        singlePart(_keyword('function')),
        optionalListPart(_ifNotExists),
        singlePart(_objectName),
      ];

  late final SqlGreenParser _functionClass = sqlNode(SqlSyn.createFunction, [
    ..._functionHead,
    singlePart(_keyword('as')),
    singlePart(stringToken()),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('using')),
        singlePart(_functionResource),
        manyParts(pairParts(symbolToken(','), _functionResource)),
      ]),
    ),
  ]).flatMap(
    (green) => _validatedTemporaryName(green, 'temporary function name'),
  );

  late final SqlGreenParser _functionUdf = sqlNode(SqlSyn.createFunction, [
    ..._functionHead,
    singlePart(symbolToken('(')),
    optionalListPart(_functionParameters),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    optionalPart(_functionReturns),
    manyParts(singlePart(_routineCharacteristic)),
    singlePart(_keyword('return')),
    singlePart(grammar.query | expressions.expression),
  ]).flatMap(
    (green) => _validatedTemporaryName(green, 'temporary function name'),
  );

  late final SqlGreenParser _functionResource = sqlNode(
    SqlSyn.functionResource,
    [singlePart(identifierToken()), singlePart(stringToken())],
  );

  late final SqlGreenListParser _functionParameters = greenSeq([
    singlePart(_functionParameter),
    manyParts(pairParts(symbolToken(','), _functionParameter)),
  ]);

  /// One SQL UDF parameter: `name type` followed by any parameter options.
  late final SqlGreenParser _functionParameter =
      sqlNode(SqlSyn.functionParameter, [
        singlePart(expressions.identifierNameParser),
        singlePart(expressions.typeNameParser),
        manyParts(singlePart(_functionParameterOption)),
      ]);

  late final SqlGreenParser _functionParameterOption =
      sqlNode(SqlSyn.functionParameterOption, [
        singlePart(_keyword('not')),
        singlePart(_keyword('null')),
      ]) |
      sqlNode(SqlSyn.functionParameterOption, [
        singlePart(_keyword('default')),
        singlePart(expressions.expression),
      ]) |
      sqlNode(SqlSyn.functionParameterOption, [
        singlePart(_keyword('comment')),
        singlePart(stringToken()),
      ]);

  /// `RETURNS type` or `RETURNS TABLE (...)`.
  late final SqlGreenParser _functionReturns = sqlNode(SqlSyn.functionReturns, [
    singlePart(_keyword('returns')),
    singlePart(_functionReturnType),
  ]);

  late final SqlGreenParser _functionReturnType =
      sqlNode(SqlSyn.functionTableReturns, [
        singlePart(_keyword('table')),
        optionalListPart(
          greenSeq([
            singlePart(symbolToken('(')),
            singlePart(expressions.colTypeListParser),
            singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
          ]),
        ),
      ]) |
      expressions.typeNameParser;

  late final SqlGreenParser _routineCharacteristic =
      _routineLanguage |
      _routineSpecific |
      _routineDeterministic |
      _routineDataAccess |
      _routineNullCall |
      _routineComment |
      _routineSecurity |
      sqlNode(SqlSyn.routineCharacteristic, [singlePart(collationSpec)]);

  late final SqlGreenParser _routineLanguage =
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('language')),
        singlePart(_keyword('sql') | _keyword('identifier')),
      ]);

  late final SqlGreenParser _routineSpecific =
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('specific')),
        singlePart(expressions.identifierNameParser),
      ]);

  late final SqlGreenParser _routineDeterministic =
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('deterministic')),
      ]) |
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('not')),
        singlePart(_keyword('deterministic')),
      ]);

  late final SqlGreenParser _routineDataAccess =
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('no')),
        singlePart(_keyword('sql')),
      ]) |
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('contains')),
        singlePart(_keyword('sql')),
      ]) |
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('reads')),
        singlePart(_keyword('sql')),
        singlePart(_keyword('data')),
      ]) |
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('modifies')),
        singlePart(_keyword('sql')),
        singlePart(_keyword('data')),
      ]);

  late final SqlGreenParser _routineNullCall =
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('returns')),
        singlePart(_keyword('null')),
        singlePart(_keyword('on')),
        singlePart(_keyword('null')),
        singlePart(_keyword('input')),
      ]) |
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('called')),
        singlePart(_keyword('on')),
        singlePart(_keyword('null')),
        singlePart(_keyword('input')),
      ]);

  late final SqlGreenParser _routineComment = sqlNode(
    SqlSyn.routineCharacteristic,
    [singlePart(_keyword('comment')), singlePart(stringToken())],
  );

  late final SqlGreenParser _routineSecurity =
      sqlNode(SqlSyn.routineCharacteristic, [
        singlePart(_keyword('sql')),
        singlePart(_keyword('security')),
        singlePart(_keyword('invoker') | _keyword('definer')),
      ]);

  /// `ALTER TABLE ...`, `ALTER VIEW ...`, or `ALTER SCHEMA|DATABASE ...`.
  late final SqlGreenParser alter = _alterTable | _alterView | _alterSchema;

  late final SqlGreenParser _alterTable = sqlNode(SqlSyn.alterTable, [
    singlePart(_keyword('alter')),
    singlePart(_keyword('table')),
    singlePart(_objectName),
    singlePart(_alterTableBody),
  ]);

  late final SqlGreenParser _alterTableBody =
      _alterRenameColumn |
      _alterRenameTable |
      _alterAddColumns |
      _alterDropColumns |
      _alterAddPartition |
      _alterRenamePartition |
      _alterSetProperties |
      _alterUnsetProperties |
      _alterSetSerde |
      _alterSetLocation |
      _alterColumnActions |
      _alterChangeType;

  late final SqlGreenParser _alterRenameTable =
      sqlNode(SqlSyn.alterRenameTable, [
        singlePart(_keyword('rename')),
        singlePart(_keyword('to')),
        singlePart(_objectName),
      ]);

  late final SqlGreenParser _alterRenameColumn =
      sqlNode(SqlSyn.alterRenameColumn, [
        singlePart(_keyword('rename')),
        singlePart(_keyword('column')),
        singlePart(_objectName),
        singlePart(_keyword('to')),
        singlePart(_objectName),
      ]);

  late final SqlGreenParser _alterAddColumns =
      _alterAddColumnsParen | _alterAddColumnsBare;

  late final SqlGreenParser _alterAddColumnsParen =
      sqlNode(SqlSyn.alterAddColumns, [
        singlePart(_keyword('add')),
        singlePart(_keyword('column') | _keyword('columns')),
        singlePart(symbolToken('(')),
        singlePart(_alterColumnDefinition),
        manyParts(pairParts(symbolToken(','), _alterColumnDefinition)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  late final SqlGreenParser _alterAddColumnsBare =
      sqlNode(SqlSyn.alterAddColumns, [
        singlePart(_keyword('add')),
        singlePart(_keyword('column') | _keyword('columns')),
        singlePart(_alterColumnDefinition),
        manyParts(pairParts(symbolToken(','), _alterColumnDefinition)),
      ]);

  /// One `name type [NOT NULL] [DEFAULT expression] [COMMENT '...']
  /// [FIRST | AFTER name]` added column.
  late final SqlGreenParser _alterColumnDefinition =
      sqlNode(SqlSyn.alterColumnDefinition, [
        singlePart(_objectName),
        singlePart(expressions.typeNameParser),
        manyParts(singlePart(_alterColumnDescriptor)),
      ]);

  late final SqlGreenParser _alterColumnDescriptor =
      sqlNode(SqlSyn.alterColumnOption, [
        singlePart(_keyword('not')),
        singlePart(_keyword('null')),
      ]) |
      sqlNode(SqlSyn.alterColumnDefault, [
        singlePart(_keyword('default')),
        singlePart(expressions.expression),
      ]) |
      commentSpec |
      columnPosition;

  late final SqlGreenParser _alterDropColumns =
      _alterDropColumnsParen | _alterDropColumnsBare;

  late final SqlGreenParser _alterDropColumnsParen =
      sqlNode(SqlSyn.alterDropColumns, [
        singlePart(_keyword('drop')),
        singlePart(_keyword('column') | _keyword('columns')),
        optionalListPart(_ifExists),
        singlePart(symbolToken('(')),
        singlePart(_objectName),
        manyParts(pairParts(symbolToken(','), _objectName)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  late final SqlGreenParser _alterDropColumnsBare =
      sqlNode(SqlSyn.alterDropColumns, [
        singlePart(_keyword('drop')),
        singlePart(_keyword('column') | _keyword('columns')),
        optionalListPart(_ifExists),
        singlePart(_objectName),
        manyParts(pairParts(symbolToken(','), _objectName)),
      ]);

  late final SqlGreenParser _alterAddPartition =
      sqlNode(SqlSyn.alterAddPartition, [
        singlePart(_keyword('add')),
        optionalListPart(_ifNotExists),
        singlePart(_partitionSpecLocation),
        manyParts(singlePart(_partitionSpecLocation)),
      ]);

  late final SqlGreenParser _partitionSpecLocation = sqlNode(
    SqlSyn.partitionSpecLocation,
    [singlePart(_partitionSpec), optionalPart(locationSpec)],
  );

  late final SqlGreenParser _alterRenamePartition =
      sqlNode(SqlSyn.alterRenamePartition, [
        singlePart(_partitionSpec),
        singlePart(_keyword('rename')),
        singlePart(_keyword('to')),
        singlePart(_partitionSpec),
      ]);

  /// The `PARTITION (...)` specification, shared with `INSERT`.
  SqlGreenParser get partitionSpec => _partitionSpec;

  late final SqlGreenParser _partitionSpec = sqlNode(SqlSyn.partitionSpec, [
    singlePart(_keyword('partition')),
    singlePart(symbolToken('(')),
    singlePart(_partitionValue),
    manyParts(pairParts(symbolToken(','), _partitionValue)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenParser _partitionValue = sqlNode(SqlSyn.partitionValue, [
    singlePart(expressions.identifierNameParser),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('=')),
        singlePart(_keyword('default') | expressions.expression),
      ]),
    ),
  ]);

  late final SqlGreenParser _alterSetProperties =
      sqlNode(SqlSyn.alterSetProperties, [
        singlePart(_keyword('set')),
        singlePart(_keyword('tblproperties')),
        singlePart(grammar.propertyListParser),
      ]);

  late final SqlGreenParser _alterUnsetProperties =
      sqlNode(SqlSyn.alterUnsetProperties, [
        singlePart(_keyword('unset')),
        singlePart(_keyword('tblproperties')),
        optionalListPart(_ifExists),
        singlePart(grammar.propertyListParser),
      ]);

  late final SqlGreenParser _alterSetSerde =
      sqlNode(SqlSyn.alterSetSerde, [
        singlePart(_keyword('set')),
        singlePart(_keyword('serde')),
        singlePart(stringToken()),
        optionalListPart(
          greenSeq([
            singlePart(_keyword('with')),
            singlePart(_keyword('serdeproperties')),
            singlePart(grammar.propertyListParser),
          ]),
        ),
      ]) |
      sqlNode(SqlSyn.alterSetSerde, [
        singlePart(_keyword('set')),
        singlePart(_keyword('serdeproperties')),
        singlePart(grammar.propertyListParser),
      ]);

  late final SqlGreenParser _alterSetLocation =
      sqlNode(SqlSyn.alterSetLocation, [
        optionalPart(_partitionSpec),
        singlePart(_keyword('set')),
        singlePart(locationSpec),
      ]);

  late final SqlGreenParser _alterColumnActions =
      sqlNode(SqlSyn.alterColumnActions, [
        singlePart(_keyword('alter') | _keyword('change')),
        optionalPart(_keyword('column')),
        singlePart(_alterColumnAction),
        manyParts(pairParts(symbolToken(','), _alterColumnAction)),
      ]);

  late final SqlGreenParser _alterColumnAction = sqlNode(
    SqlSyn.alterColumnAction,
    [singlePart(_objectName), singlePart(_alterColumnActionValue)],
  );

  late final SqlGreenParser _alterColumnActionValue =
      sqlNode(SqlSyn.alterColumnActionValue, [
        singlePart(_keyword('type')),
        singlePart(expressions.typeNameParser),
      ]) |
      sqlNode(SqlSyn.alterColumnActionValue, [singlePart(commentSpec)]) |
      sqlNode(SqlSyn.alterColumnActionValue, [singlePart(columnPosition)]) |
      sqlNode(SqlSyn.alterColumnActionValue, [
        singlePart(_keyword('set')),
        singlePart(_keyword('not')),
        singlePart(_keyword('null')),
      ]) |
      sqlNode(SqlSyn.alterColumnActionValue, [
        singlePart(_keyword('drop')),
        singlePart(_keyword('not')),
        singlePart(_keyword('null')),
      ]);

  /// The Hive `CHANGE [COLUMN] name type [FIRST | AFTER name]` spelling.
  late final SqlGreenParser _alterChangeType =
      sqlNode(SqlSyn.alterColumnActions, [
        singlePart(_keyword('change')),
        optionalPart(_keyword('column')),
        singlePart(_objectName),
        singlePart(expressions.typeNameParser),
        optionalPart(columnPosition),
      ]);

  /// `FIRST` or `AFTER name`.
  late final SqlGreenParser columnPosition =
      sqlNode(SqlSyn.columnPosition, [singlePart(_keyword('first'))]) |
      sqlNode(SqlSyn.columnPosition, [
        singlePart(_keyword('after')),
        singlePart(expressions.identifierNameParser),
      ]);

  late final SqlGreenParser _alterView = sqlNode(SqlSyn.alterView, [
    singlePart(_keyword('alter')),
    singlePart(_keyword('view')),
    singlePart(_objectName),
    singlePart(_alterViewBody),
  ]);

  late final SqlGreenParser _alterViewBody =
      _alterViewSchema |
      _alterSetProperties |
      _alterUnsetProperties |
      _alterViewQuery;

  late final SqlGreenParser _alterViewQuery = sqlNode(SqlSyn.alterViewQuery, [
    optionalPart(_keyword('as')),
    singlePart(grammar.query),
  ]);

  late final SqlGreenParser _alterViewSchema = sqlNode(SqlSyn.alterViewSchema, [
    singlePart(schemaBinding),
  ]);

  late final SqlGreenParser _alterSchema = sqlNode(SqlSyn.alterSchema, [
    singlePart(_keyword('alter')),
    singlePart(_keyword('schema') | _keyword('database')),
    singlePart(_objectName),
    singlePart(_alterSchemaBody),
  ]);

  late final SqlGreenParser _alterSchemaBody =
      sqlNode(SqlSyn.alterSetProperties, [
        singlePart(_keyword('set')),
        singlePart(_keyword('dbproperties') | _keyword('properties')),
        singlePart(grammar.propertyListParser),
      ]) |
      sqlNode(SqlSyn.alterUnsetProperties, [
        singlePart(_keyword('unset')),
        singlePart(_keyword('dbproperties') | _keyword('properties')),
        optionalListPart(_ifExists),
        singlePart(grammar.propertyListParser),
      ]) |
      sqlNode(SqlSyn.alterSetLocation, [
        singlePart(_keyword('set')),
        singlePart(locationSpec),
      ]) |
      sqlNode(SqlSyn.alterSetCollation, [singlePart(collationSpec)]);

  /// `DROP TABLE`, `DROP VIEW`, `DROP [TEMPORARY] FUNCTION`,
  /// `DROP SCHEMA|DATABASE`, or `DROP TEMPORARY VARIABLE|VAR`.
  late final SqlGreenParser drop =
      _dropTable | _dropView | _dropFunction | _dropNamespace | _dropVariable;

  late final SqlGreenParser _dropTable = sqlNode(SqlSyn.drop, [
    singlePart(_keyword('drop')),
    singlePart(_keyword('table')),
    optionalListPart(_ifExists),
    singlePart(_objectName),
    optionalPart(_keyword('purge')),
  ]);

  late final SqlGreenParser _dropView = sqlNode(SqlSyn.drop, [
    singlePart(_keyword('drop')),
    singlePart(_keyword('view')),
    optionalListPart(_ifExists),
    singlePart(_objectName),
  ]);

  late final SqlGreenParser _dropFunction = sqlNode(SqlSyn.drop, [
    singlePart(_keyword('drop')),
    optionalPart(_temporary),
    singlePart(_keyword('function')),
    optionalListPart(_ifExists),
    singlePart(_objectName),
  ]).flatMap(
    (green) => _validatedTemporaryName(green, 'temporary function name'),
  );

  /// A temporary object name is unqualified, so a dotted name is rejected.
  Parser<ParseError, SqlGreen> _validatedTemporaryName(
    SqlGreen green,
    String error,
  ) {
    final children = _childrenOf(green);
    final temporary = children.any((child) {
      final word = significantText(child)?.toLowerCase();
      return word == 'temporary' || word == 'temp';
    });
    if (!temporary) return succeed<ParseError, SqlGreen>(green);
    for (final child in children) {
      if (child is! GreenTree<SqlTok, SqlSyn>) continue;
      if (child.kind == SqlSyn.identifierLiteName &&
          GreenNodeOps.toSource(child).contains('.')) {
        return failure<ParseError, SqlGreen>(CustomError(error, Location.zero));
      }
      if (child.kind == SqlSyn.qualifiedName &&
          child.children
                  .where(
                    (part) =>
                        part is GreenTree<SqlTok, SqlSyn> &&
                        part.kind == SqlSyn.identifierName,
                  )
                  .length >
              1) {
        return failure<ParseError, SqlGreen>(CustomError(error, Location.zero));
      }
    }
    return succeed<ParseError, SqlGreen>(green);
  }

  List<SqlGreen> _childrenOf(SqlGreen green) =>
      green is GreenTree<SqlTok, SqlSyn> ? green.children : const [];

  late final SqlGreenParser _dropNamespace = sqlNode(SqlSyn.drop, [
    singlePart(_keyword('drop')),
    singlePart(_keyword('schema') | _keyword('database')),
    optionalListPart(_ifExists),
    singlePart(_objectName),
    optionalPart(_keyword('cascade') | _keyword('restrict')),
  ]);

  late final SqlGreenParser _dropVariable = sqlNode(SqlSyn.drop, [
    singlePart(_keyword('drop')),
    singlePart(_temporary),
    singlePart(_keyword('variable') | _keyword('var')),
    optionalListPart(_ifExists),
    singlePart(_objectName),
  ]);

  /// The object name of a statement: an `IDENTIFIER(expression)` reference or
  /// a multipart name. Shared with `INSERT`.
  SqlGreenParser get objectName => _objectName;

  late final SqlGreenParser _objectName =
      expressions.identifierLiteNameParser | expressions.qualifiedNameParser;

  late final SqlGreenParser _temporary =
      _keyword('temporary') | _keyword('temp');

  late final SqlGreenListParser _ifExists = greenSeq([
    singlePart(_keyword('if')),
    singlePart(_keyword('exists')),
  ]);

  /// `OPTIONS (key value, ...)`.
  SqlGreenParser get optionsClause => _optionsClause;

  late final SqlGreenParser _optionsClause = sqlNode(SqlSyn.optionsClause, [
    singlePart(_keyword('options')),
    singlePart(grammar.propertyListParser),
  ]);

  /// `PARTITIONED BY (field, ...)`.
  late final SqlGreenParser partitionBy = sqlNode(SqlSyn.partitionBy, [
    singlePart(_keyword('partitioned')),
    singlePart(_keyword('by')),
    singlePart(symbolToken('(')),
    singlePart(_partitionField),
    manyParts(pairParts(symbolToken(','), _partitionField)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  /// `CLUSTERED BY (name, ...) [SORTED BY (name [ASC|DESC], ...)]
  /// INTO n BUCKETS`.
  late final SqlGreenParser bucketSpec = sqlNode(SqlSyn.bucketSpec, [
    singlePart(_keyword('clustered')),
    singlePart(_keyword('by')),
    singlePart(symbolToken('(')),
    singlePart(expressions.identifierNameParser),
    manyParts(pairParts(symbolToken(','), expressions.identifierNameParser)),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
    optionalListPart(
      greenSeq([
        singlePart(_keyword('sorted')),
        singlePart(_keyword('by')),
        singlePart(symbolToken('(')),
        singlePart(_bucketSort),
        manyParts(pairParts(symbolToken(','), _bucketSort)),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
    singlePart(_keyword('into')),
    singlePart(expressions.integerValue),
    singlePart(_keyword('buckets')),
  ]);

  late final SqlGreenParser _bucketSort = sqlNode(SqlSyn.bucketSort, [
    singlePart(expressions.identifierNameParser),
    optionalPart(_keyword('asc') | _keyword('desc')),
  ]);

  /// One partition field: a typed column or an identity qualified name.
  late final SqlGreenParser _partitionField =
      sqlNode(SqlSyn.partitionColumn, [
        singlePart(expressions.tableColumnParser),
      ]) |
      sqlNode(SqlSyn.partitionTransform, [
        singlePart(expressions.qualifiedNameParser),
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
