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
    singlePart(createTable | createView | drop | createFunction),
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
    optionalListPart(singlePart(_optionsClause)),
    optionalListPart(singlePart(partitionBy)),
    optionalListPart(singlePart(bucketSpec)),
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

  /// The object name of a DDL statement: an `IDENTIFIER(expression)` reference
  /// or a multipart name.
  late final SqlGreenParser _objectName =
      expressions.identifierLiteNameParser | expressions.qualifiedNameParser;

  late final SqlGreenParser _temporary =
      _keyword('temporary') | _keyword('temp');

  late final SqlGreenListParser _ifExists = greenSeq([
    singlePart(_keyword('if')),
    singlePart(_keyword('exists')),
  ]);

  /// `OPTIONS (key value, ...)`.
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
    singlePart(numberToken()),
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
