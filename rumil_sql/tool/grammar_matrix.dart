/// Build the Spark 4.2.1 grammar coverage matrix.
///
/// Reads the pinned `SqlBaseLexer.g4` and `SqlBaseParser.g4` from
/// `.reference/grammar/`, enumerates every parser rule and alternative and
/// every lexer rule, attributes rules to statement classes by reachability
/// from the `statement` alternatives, and records a status for each rule:
///
/// * `tested` — implemented and named by the Dart test suite,
/// * `implemented` — implemented but not named by a test,
/// * `partial` — some alternatives implemented,
/// * `missing` — no alternative implemented.
///
/// The implemented set is a hand audit of `lib/src` against the pinned
/// grammar; the rule and alternative counts are mechanical. Writes
/// `conformance/out/grammar-matrix.json` and `.md`.
///
/// Run from the package root: `dart run tool/grammar_matrix.dart`.
library;

import 'dart:convert';
import 'dart:io';

const String _defaultReference = '.reference';
const String _defaultOut = 'conformance/out';
late String _parserGrammar;
late String _lexerGrammar;
late String _manifest;
late String _output;

String _arg(List<String> args, String name, String fallback) {
  final prefix = '--$name=';
  for (final arg in args) {
    if (arg.startsWith(prefix)) return arg.substring(prefix.length);
  }
  return fallback;
}

/// One parser rule.
final class ParserRule {
  /// Creates a rule.
  ParserRule({
    required this.name,
    required this.line,
    required this.alternatives,
    required this.body,
  });

  /// Rule name.
  final String name;

  /// One-based line in the grammar.
  final int line;

  /// Alternative texts.
  final List<String> alternatives;

  /// The rule body.
  final String body;

  /// Implemented alternatives from the audit.
  int implemented = 0;

  /// Whether the rule is only partly implemented.
  bool partial = false;

  /// Whether the rule belongs to an out-of-scope configuration.
  bool outOfScope = false;

  /// Statement classes reachable from this rule.
  final Set<String> classes = {};

  /// Rule status.
  String get status {
    if (outOfScope) return 'out-of-scope';
    if (implemented == 0 && !partial) return 'missing';
    if (partial) return 'partial';
    return tested ? 'tested' : 'implemented';
  }

  /// Whether a Dart test names the rule's construct.
  bool tested = false;
}

/// One lexer rule.
final class LexerRule {
  /// Creates a rule.
  LexerRule({
    required this.name,
    required this.line,
    required this.body,
    required this.fragment,
  });

  /// Rule name.
  final String name;

  /// One-based line.
  final int line;

  /// Rule body.
  final String body;

  /// Whether the rule is an ANTLR fragment.
  final bool fragment;

  /// Literal alternatives, when the rule is a keyword or symbol rule.
  final List<String> literals = [];

  /// Statement classes that reference the token.
  final Set<String> classes = {};

  /// `tested`, `implemented`, `partial`, or `missing`.
  String status = 'missing';
}

/// Curated parser coverage from the audit of `lib/src`.
const Map<String, int> _implementedAlternatives = {
  'singleStatement': 1,
  'statement': 92,
  'resource': 1,
  'defaultExpression': 1,
  'colDefinitionList': 1,
  'colDefinition': 1,
  'materializedView': 1,
  'streamingTable': 1,
  'createPipelineDatasetHeader': 1,
  'createPipelineFlowHeader': 1,
  'configKey': 1,
  'configValue': 1,
  'unsupportedHiveNativeCommands': 44,
  'columnConstraintDefinition': 1,
  'columnConstraint': 3,
  'tableConstraintDefinition': 1,
  'tableConstraint': 3,
  'checkConstraint': 1,
  'uniqueSpec': 2,
  'uniqueConstraint': 1,
  'referenceSpec': 1,
  'foreignKeyConstraint': 1,
  'constraintCharacteristic': 2,
  'enforcedCharacteristic': 2,
  'relyCharacteristic': 2,
  'tableElementList': 1,
  'tableElement': 2,
  'qualifiedColTypeWithPositionList': 1,
  'qualifiedColTypeWithPosition': 1,
  'colDefinitionDescriptorWithPosition': 4,
  'generationExpression': 2,
  'identityColSpec': 1,
  'sequenceGeneratorOption': 2,
  'sequenceGeneratorStartOrStep': 2,
  'createTableHeader': 1,
  'clusterBySpec': 1,
  'skewSpec': 1,
  'createTableClauses': 1,
  'expressionPropertyList': 1,
  'expressionProperty': 2,
  'codeLiteral': 1,
  'comment': 2,
  'multipartIdentifierPropertyList': 1,
  'multipartIdentifierProperty': 1,
  'constantList': 1,
  'nestedConstantList': 1,
  'transformArgument': 2,
  'colDefinitionOption': 5,
  'routineCharacteristics': 1,
  'routineLanguage': 1,
  'specificName': 1,
  'deterministic': 2,
  'sqlDataAccess': 4,
  'nullCall': 2,
  'rightsClause': 2,
  'singleQuery': 1,
  'singleExpression': 1,
  'singleTableIdentifier': 1,
  'singleMultipartIdentifier': 1,
  'singleFunctionIdentifier': 1,
  'singleDataType': 1,
  'namespace': 3,
  'namespaces': 3,
  'replaceTableHeader': 1,
  'executeImmediate': 1,
  'executeImmediateUsing': 2,
  'setResetStatement': 13,
  'pathElement': 6,
  'timezone': 2,
  'assignmentList': 1,
  'assignment': 1,
  'describeRelation': 1,
  'describeQuery': 1,
  'describeFunction': 1,
  'describeFuncName': 7,
  'describeColName': 1,
  'showTables': 1,
  'showTableExtended': 1,
  'showTblProperties': 1,
  'showColumns': 1,
  'showViews': 1,
  'showCreateTable': 1,
  'dmlStatementNoWith': 5,
  'setClause': 1,
  'matchedClause': 1,
  'notMatchedClause': 1,
  'matchedAction': 3,
  'notMatchedAction': 2,
  'notMatchedBySourceClause': 1,
  'notMatchedBySourceAction': 2,
  'insertInto': 6,
  'multiInsertQueryBody': 1,
  'alterColumnSpecList': 1,
  'alterColumnSpec': 1,
  'alterColumnAction': 6,
  'colPosition': 2,
  'partitionSpec': 1,
  'partitionSpecLocation': 1,
  'partitionVal': 2,
  'variable': 2,
  'variableDefaultExpression': 1,
  'identifierReference': 2,
  'queryTerm': 6,
  'queryPrimary': 5,
  'fromStatement': 1,
  'fromStatementBody': 2,
  'querySpecification': 2,
  'selectClause': 1,
  'hint': 1,
  'hintStatement': 2,
  'transformClause': 1,
  'lateralView': 1,
  'rowFormat': 2,
  'setQuantifier': 2,
  'namedExpression': 1,
  'namedExpressionSeq': 1,
  'expression': 1,
  'booleanExpression': 5,
  'predicate': 9,
  'errorCapturingNot': 2,
  'valueExpression': 9,
  'shiftOperator': 3,
  'ctes': 1,
  'namedQuery': 1,
  'primaryExpression': 30,
  'literalType': 8,
  'constant': 8,
  'query': 1,
  'comparisonOperator': 8,
  'arithmeticOperator': 11,
  'predicateOperator': 4,
  'booleanValue': 2,
  'interval': 1,
  'multiUnitsInterval': 1,
  'unitToUnitInterval': 1,
  'errorCapturingMultiUnitsInterval': 1,
  'errorCapturingUnitToUnitInterval': 1,
  'unitInMultiUnits': 20,
  'unitInUnitToUnit': 6,
  'intervalValue': 1,
  'datetimeUnit': 11,
  'primitiveType': 3,
  'nonTrivialPrimitiveType': 9,
  'withLocalTimeZone': 1,
  'withoutTimeZone': 1,
  'trivialPrimitiveType': 18,
  'dataType': 4,
  'commentSpec': 1,
  'locationSpec': 1,
  'tableProvider': 1,
  'createFileFormat': 2,
  'fileFormat': 2,
  'storageHandler': 1,
  'schemaBinding': 1,
  'collationSpec': 1,
  'collateClause': 1,
  'identifierComment': 1,
  'identifierCommentList': 1,
  'bucketSpec': 1,
  'partitionField': 2,
  'partitionFieldList': 1,
  'transform': 2,
  'orderedIdentifier': 1,
  'orderedIdentifierList': 1,
  'colType': 1,
  'colTypeList': 1,
  'complexColType': 1,
  'complexColTypeList': 1,
  'whenClause': 1,
  'functionName': 6,
  'functionArgument': 2,
  'namedArgumentExpression': 1,
  'semiStructuredExtractionPath': 1,
  'jsonPathIdentifier': 2,
  'jsonPathBracketedIdentifier': 1,
  'jsonPathFirstPart': 3,
  'jsonPathParts': 4,
  'expressionSeq': 1,
  'qualifiedName': 1,
  'identifier': 2,
  'simpleIdentifier': 2,
  'simpleStrictIdentifier': 4,
  'strictIdentifier': 5,
  'number': 10,
  'integerValue': 2,
  'stringLit': 1,
  'quotedIdentifier': 2,
  'backQuotedIdentifier': 1,
  'namedParameterMarker': 1,
  'parameterMarker': 2,
  'relation': 1,
  'sample': 1,
  'sampleMethod': 4,
  'joinRelation': 2,
  'nearestByClause': 1,
  'joinType': 7,
  'joinCriteria': 2,
  'relationPrimary': 7,
  'streamRelationPrimary': 4,
  'temporalClause': 2,
  'changesClause': 2,
  'streamChangesClause': 2,
  'watermarkClause': 1,
  'identifiedByClause': 1,
  'optionsClause': 1,
  'version': 2,
  'tableFunctionCallWithTrailingClauses': 1,
  'exceptClause': 1,
  'relationExtension': 3,
  'pivotClause': 1,
  'pivotColumn': 2,
  'pivotValue': 1,
  'unpivotClause': 1,
  'unpivotNullClause': 1,
  'unpivotOperator': 1,
  'unpivotSingleValueColumnClause': 1,
  'unpivotMultiValueColumnClause': 1,
  'unpivotColumnSet': 1,
  'unpivotValueColumn': 1,
  'unpivotNameColumn': 1,
  'unpivotColumnAndAlias': 1,
  'unpivotColumn': 1,
  'unpivotAlias': 1,
  'inlineTable': 1,
  'tableFunctionCall': 1,
  'functionTableArgument': 2,
  'functionTableSubqueryArgument': 3,
  'functionTableReferenceArgument': 2,
  'functionTableNamedArgumentExpression': 1,
  'tableArgumentPartitioning': 1,
  'tableAlias': 1,
  'identifierList': 1,
  'identifierSeq': 1,
  'propertyList': 1,
  'property': 2,
  'propertyKey': 1,
  'propertyKeyOrStringLit': 2,
  'propertyKeyOrStringLitNoCoalesce': 2,
  'propertyValue': 4,
  'singleStringLitWithoutMarker': 2,
  'singleStringLit': 2,
  'multipartIdentifier': 1,
  'multipartIdentifierList': 1,
  'tableIdentifier': 1,
  'functionIdentifier': 1,
  'fromClause': 1,
  'whereClause': 1,
  'havingClause': 1,
  'qualifyClause': 1,
  'groupByClause': 2,
  'groupingAnalytics': 2,
  'groupingElement': 2,
  'groupingSet': 2,
  'sortItem': 1,
  'queryOrganization': 1,
  'errorCapturingIdentifier': 1,
  'errorCapturingIdentifierExtra': 2,
  'nonReserved': 1,
  'strictNonReserved': 16,
  'operatorPipeRightSide': 13,
  'operatorPipeSetAssignmentSeq': 1,
  'aggregationClause': 2,
  'windowSpec': 3,
  'windowClause': 1,
  'namedWindow': 1,
  'windowFrame': 4,
  'frameBound': 3,
};

/// Rules whose single alternative is handled only in part.
///
/// The alternative counts cannot show a missing optional subclause, so these
/// stay partial even when `implemented == alternatives`. `selectClause`,
/// `relation`, `fromClause`, and `tableFunctionCall` left this set in
/// increment 79: their optional subclauses are implemented, with the
/// zero-hint SELECT counting as the optional-hint case.
const Set<String> _subclausePartialRules = {};

/// Test keywords per parser rule. A rule is `tested` when any keyword appears
/// in the Dart test suite.
const Map<String, List<String>> _testKeywords = {
  'singleStatement': ['parseOk'],
  'statement': ['parseOk'],
  'singleQuery': ['parseOk'],
  'singleExpression': ['parseOk'],
  'singleTableIdentifier': ['parseOk'],
  'singleMultipartIdentifier': ['parseOk'],
  'singleFunctionIdentifier': ['parseOk'],
  'singleDataType': ['parseOk'],
  'namespace': ['SCHEMA', 'DATABASE', 'NAMESPACE'],
  'namespaces': ['SHOW DATABASES', 'SHOW SCHEMAS', 'SHOW NAMESPACES'],
  'setResetStatement': ['SET PATH', 'SET TIME ZONE', 'SET VARIABLE'],
  'pathElement': ['SET PATH'],
  'timezone': ['SET TIME ZONE'],
  'assignmentList': ['SET VARIABLE'],
  'assignment': ['SET VARIABLE'],
  'multiInsertQueryBody': ['INSERT INTO'],
  'insertInto': ['REPLACE WHERE', 'DIRECTORY'],
  'notMatchedBySourceClause': ['NOT MATCHED BY SOURCE'],
  'notMatchedBySourceAction': ['NOT MATCHED BY SOURCE'],
  'dmlStatementNoWith': ['INSERT INTO'],
  'replaceTableHeader': ['REPLACE TABLE'],
  'executeImmediate': ['EXECUTE IMMEDIATE'],
  'executeImmediateUsing': ['EXECUTE IMMEDIATE', 'USING'],
  'setClause': ['UPDATE'],
  'matchedClause': ['WHEN MATCHED'],
  'notMatchedClause': ['WHEN NOT MATCHED'],
  'matchedAction': ['WHEN MATCHED'],
  'notMatchedAction': ['WHEN NOT MATCHED'],
  'describeRelation': ['DESCRIBE', 'DESC'],
  'describeQuery': ['DESCRIBE QUERY', 'DESCRIBE SELECT', 'DESC QUERY'],
  'describeFunction': ['DESCRIBE FUNCTION', 'DESC FUNCTION'],
  'describeFuncName': ['DESCRIBE FUNCTION', 'DESC FUNCTION'],
  'describeColName': ['desc formatted char_tbl c'],
  'showTables': ['SHOW TABLES'],
  'showTableExtended': ['SHOW TABLE EXTENDED'],
  'showTblProperties': ['SHOW TBLPROPERTIES'],
  'showColumns': ['SHOW COLUMNS'],
  'showViews': ['SHOW VIEWS'],
  'showCreateTable': ['SHOW CREATE TABLE'],
  'alterColumnSpecList': ['ALTER TABLE'],
  'alterColumnSpec': ['ALTER TABLE'],
  'alterColumnAction': ['SET DEFAULT', 'DROP DEFAULT'],
  'colPosition': ['FIRST'],
  'partitionSpec': ['PARTITION'],
  'partitionSpecLocation': ['PARTITION'],
  'partitionVal': ['PARTITION'],
  'variable': ['VARIABLE', 'VAR'],
  'variableDefaultExpression': ['DECLARE'],
  'identifierReference': ['IDENTIFIER('],
  'queryTerm': ['SELECT'],
  'queryPrimary': ['SELECT', 'VALUES'],
  'fromStatement': ['FROM'],
  'fromStatementBody': ['FROM'],
  'querySpecification': ['FROM'],
  'transformClause': ['TRANSFORM', 'USING'],
  'lateralView': ['LATERAL VIEW'],
  'rowFormat': ['ROW FORMAT'],
  'commentSpec': ['COMMENT'],
  'locationSpec': ['LOCATION'],
  'tableProvider': ['USING'],
  'createFileFormat': ['STORED AS', 'STORED BY'],
  'fileFormat': ['INPUTFORMAT'],
  'storageHandler': ['WITH SERDEPROPERTIES'],
  'resource': ['USING JAR'],
  'defaultExpression': ['DEFAULT'],
  'colDefinitionList': ['DEFAULT'],
  'colDefinition': ['DEFAULT'],
  'colDefinitionOption': ['DEFAULT'],
  'columnConstraintDefinition': ['PRIMARY KEY'],
  'columnConstraint': ['PRIMARY KEY'],
  'tableConstraintDefinition': ['FOREIGN KEY'],
  'tableConstraint': ['FOREIGN KEY'],
  'checkConstraint': ['CHECK ('],
  'uniqueSpec': ['PRIMARY KEY'],
  'uniqueConstraint': ['PRIMARY KEY ('],
  'referenceSpec': ['REFERENCES'],
  'foreignKeyConstraint': ['FOREIGN KEY'],
  'constraintCharacteristic': ['NOT ENFORCED'],
  'enforcedCharacteristic': ['NOT ENFORCED'],
  'relyCharacteristic': ['NORELY'],
  'tableElementList': ['CREATE TABLE t (a INT,'],
  'tableElement': ['FOREIGN KEY'],
  'qualifiedColTypeWithPositionList': ['ADD COLUMNS'],
  'qualifiedColTypeWithPosition': ['ADD COLUMNS'],
  'colDefinitionDescriptorWithPosition': ['AFTER b'],
  'generationExpression': ['GENERATED ALWAYS AS'],
  'identityColSpec': ['START WITH'],
  'sequenceGeneratorOption': ['INCREMENT BY'],
  'sequenceGeneratorStartOrStep': ['START WITH -1'],
  'createTableHeader': ['CREATE TEMPORARY TABLE'],
  'materializedView': ['CREATE MATERIALIZED VIEW'],
  'streamingTable': ['CREATE STREAMING TABLE'],
  'createPipelineDatasetHeader': ['CREATE MATERIALIZED VIEW'],
  'createPipelineFlowHeader': ['CREATE FLOW'],
  'configKey': ['SET "key"'],
  'configValue': ['SET "key" = `value`'],
  'unsupportedHiveNativeCommands': ['CREATE ROLE'],
  'clusterBySpec': ['CLUSTER BY ('],
  'skewSpec': ['SKEWED BY'],
  'createTableClauses': ['TBLPROPERTIES'],
  'expressionPropertyList': ['OPTIONS (k = 1 + 2'],
  'expressionProperty': ['OPTIONS (k = 1 + 2'],
  'codeLiteral': ['codeLiteral'],
  'comment': ['COMMENT ON TABLE t IS'],
  'multipartIdentifierPropertyList': ['CREATE INDEX'],
  'multipartIdentifierProperty': ['CREATE INDEX'],
  'constantList': ['SKEWED BY'],
  'nestedConstantList': ['STORED AS DIRECTORIES'],
  'transformArgument': ['bucket(4, a)'],
  'routineCharacteristics': ['CONTAINS SQL'],
  'routineLanguage': ['LANGUAGE'],
  'specificName': ['SPECIFIC'],
  'deterministic': ['DETERMINISTIC'],
  'sqlDataAccess': ['CONTAINS SQL'],
  'nullCall': ['CALLED ON NULL INPUT'],
  'rightsClause': ['SQL SECURITY'],
  'schemaBinding': ['SCHEMA', 'BINDING'],
  'collationSpec': ['COLLATION'],
  'collateClause': ['COLLATE a.b'],
  'identifierComment': ['COMMENT'],
  'identifierCommentList': ['COMMENT'],
  'bucketSpec': ['BUCKETS'],
  'partitionField': ['PARTITIONED BY'],
  'partitionFieldList': ['PARTITIONED BY'],
  'transform': ['bucket(4, a)'],
  'orderedIdentifier': ['SORTED BY'],
  'orderedIdentifierList': ['SORTED BY'],
  'colType': ['AS (a INT', 'NOT NULL'],
  'colTypeList': ['AS (a INT', 'AS (a int'],
  'propertyList': ['SERDEPROPERTIES'],
  'property': ['SERDEPROPERTIES'],
  'propertyKey': ['SERDEPROPERTIES'],
  'propertyKeyOrStringLit': ['SERDEPROPERTIES'],
  'propertyKeyOrStringLitNoCoalesce': ['SERDEPROPERTIES'],
  'propertyValue': ['SERDEPROPERTIES'],
  'singleStringLitWithoutMarker': ['SERDEPROPERTIES'],
  'selectClause': ['SELECT'],
  'hint': ['/*+ BROADCAST'],
  'hintStatement': ['/*+ BROADCAST'],
  'setQuantifier': ['DISTINCT', 'ALL'],
  'namedExpression': [' AS ', ' AS ('],
  'namedExpressionSeq': ['SELECT'],
  'expression': ['CASE'],
  'booleanExpression': ['AND', 'OR', 'EXISTS'],
  'predicate': ['BETWEEN', 'LIKE', 'IN', 'ILIKE', 'RLIKE', 'ESCAPE'],
  'errorCapturingNot': ['NOT', '!'],
  'valueExpression': ['+', '||'],
  'shiftOperator': ['<<', '>>'],
  'ctes': ['WITH'],
  'namedQuery': ['WITH'],
  'primaryExpression': [
    'CAST',
    'CASE',
    '->',
    'EXTRACT',
    'POSITION',
    'TRIM',
    'SUBSTRING',
    'OVERLAY',
    'STRUCT',
  ],
  'simpleIdentifier': ['EXTRACT('],
  'simpleStrictIdentifier': ['EXTRACT('],
  'literalType': ['DATE', 'TIMESTAMP', 'INTERVAL'],
  'constant': ['NULL', 'TRUE', '?', ':param'],
  'query': ['WITH RECURSIVE'],
  'quotedIdentifier': ['`x`', '"x"'],
  'backQuotedIdentifier': ['`x`'],
  'namedParameterMarker': [':param'],
  'parameterMarker': ['?', ':param'],
  'integerValue': ['?'],
  'singleStringLit': [':v'],
  'strictIdentifier': ['"x"'],
  'stringLit': ["'hello' 'world'"],
  'comparisonOperator': ['<>', '<='],
  'arithmeticOperator': ['*', '/'],
  'booleanValue': ['TRUE', 'FALSE'],
  'interval': ['INTERVAL'],
  'multiUnitsInterval': ['INTERVAL'],
  'unitToUnitInterval': ['INTERVAL'],
  'errorCapturingMultiUnitsInterval': ['INTERVAL 1 DAY 2 HOURS'],
  'errorCapturingUnitToUnitInterval': ["INTERVAL -'178956970-8' YEAR TO MONTH"],
  'unitInMultiUnits': ['INTERVAL 1 NANOSECOND'],
  'unitInUnitToUnit': ['YEAR TO MONTH'],
  'intervalValue': ['INTERVAL'],
  'datetimeUnit': ['DAY', 'MONTH'],
  'primitiveType': ['INT', 'STRING'],
  'nonTrivialPrimitiveType': ['DECIMAL'],
  'withLocalTimeZone': ['WITH LOCAL TIME ZONE'],
  'withoutTimeZone': ['WITHOUT TIME ZONE'],
  'trivialPrimitiveType': ['INT'],
  'dataType': ['ARRAY', 'STRUCT'],
  'complexColType': ['STRUCT'],
  'complexColTypeList': ['STRUCT'],
  'whenClause': ['WHEN'],
  'functionName': ['count('],
  'functionArgument': ['count(', '=>'],
  'functionTableArgument': ['TABLE', '=>'],
  'functionTableSubqueryArgument': ['TABLE'],
  'functionTableReferenceArgument': ['=> TABLE('],
  'functionTableNamedArgumentExpression': ['=> TABLE('],
  'tableArgumentPartitioning': ['PARTITION', 'SINGLE'],
  'namedArgumentExpression': ['=>'],
  'semiStructuredExtractionPath': ['\$.price'],
  'jsonPathIdentifier': ['\$.price'],
  'jsonPathBracketedIdentifier': ["\$['"],
  'jsonPathFirstPart': ['\$.price'],
  'jsonPathParts': ['[0]'],
  'expressionSeq': ['count('],
  'qualifiedName': ['a.b'],
  'identifier': ['identifier'],
  'relation': ['FROM'],
  'sample': ['TABLESAMPLE'],
  'sampleMethod': ['TABLESAMPLE'],
  'joinRelation': ['JOIN'],
  'nearestByClause': ['NEAREST'],
  'joinType': ['JOIN', 'LEFT'],
  'joinCriteria': ['ON', 'USING'],
  'relationPrimary': ['FROM', 'VALUES'],
  'streamRelationPrimary': ['STREAM'],
  'temporalClause': ['VERSION AS OF', 'AS OF'],
  'changesClause': ['CHANGES FROM'],
  'streamChangesClause': ['CHANGES'],
  'watermarkClause': ['WATERMARK'],
  'identifiedByClause': ['IDENTIFIED BY'],
  'optionsClause': ['WITH ('],
  'version': ['VERSION AS OF', 'AS OF'],
  'tableFunctionCallWithTrailingClauses': ['IDENTIFIED BY', 'WATERMARK'],
  'exceptClause': ['EXCEPT ('],
  'relationExtension': ['PIVOT', 'UNPIVOT', 'JOIN'],
  'pivotClause': ['PIVOT'],
  'pivotColumn': ['PIVOT'],
  'pivotValue': ['PIVOT'],
  'unpivotClause': ['UNPIVOT'],
  'unpivotNullClause': ['INCLUDE', 'EXCLUDE'],
  'unpivotOperator': ['UNPIVOT'],
  'unpivotSingleValueColumnClause': ['UNPIVOT'],
  'unpivotMultiValueColumnClause': ['UNPIVOT'],
  'unpivotColumnSet': ['UNPIVOT'],
  'unpivotValueColumn': ['UNPIVOT'],
  'unpivotNameColumn': ['UNPIVOT'],
  'unpivotColumnAndAlias': ['UNPIVOT'],
  'unpivotColumn': ['UNPIVOT'],
  'unpivotAlias': ['UNPIVOT'],
  'inlineTable': ['VALUES'],
  'tableFunctionCall': ['TABLE('],
  'tableAlias': [' AS '],
  'identifierList': ['USING'],
  'identifierSeq': ['USING'],
  'multipartIdentifier': ['a.b'],
  'multipartIdentifierList': ['DROP a.b, c.d'],
  'tableIdentifier': ['FROM'],
  'functionIdentifier': ['range('],
  'fromClause': ['FROM'],
  'whereClause': ['WHERE'],
  'havingClause': ['HAVING'],
  'qualifyClause': ['QUALIFY'],
  'groupByClause': ['GROUP BY'],
  'windowSpec': ['OVER'],
  'windowClause': ['WINDOW'],
  'namedWindow': ['WINDOW'],
  'windowFrame': ['ROWS', 'RANGE'],
  'frameBound': ['PRECEDING', 'FOLLOWING'],
  'groupingAnalytics': ['ROLLUP', 'CUBE', 'GROUPING SETS'],
  'groupingElement': ['GROUPING SETS'],
  'groupingSet': ['GROUPING SETS'],
  'sortItem': ['ORDER BY', 'DESC'],
  'queryOrganization': ['OFFSET'],
  'errorCapturingIdentifier': ['identifier'],
  'errorCapturingIdentifierExtra': ['identifier'],
  'nonReserved': [' AS '],
  'strictNonReserved': [' AS '],
  'operatorPipeRightSide': ['|>', 'AGGREGATE', 'EXTEND'],
  'operatorPipeSetAssignmentSeq': ['SET'],
  'aggregationClause': ['GROUP BY'],
};

/// Lexer rules handled by `lib/src/lexer.dart` that are not keyword or symbol
/// rules.
const Set<String> _implementedLexer = {
  'SEMICOLON',
  'STRING_LITERAL',
  'DOUBLEQUOTED_STRING',
  'BIGINT_LITERAL',
  'SMALLINT_LITERAL',
  'TINYINT_LITERAL',
  'INTEGER_VALUE',
  'EXPONENT_VALUE',
  'DECIMAL_VALUE',
  'FLOAT_LITERAL',
  'DOUBLE_LITERAL',
  'BIGDECIMAL_LITERAL',
  'IDENTIFIER',
  'BACKQUOTED_IDENTIFIER',
  'SIMPLE_COMMENT',
  'BRACKETED_COMMENT',
  'WS',
  'UNRECOGNIZED',
  'DOLLAR_QUOTED_STRING_BODY',
  'BEGIN_DOLLAR_QUOTED_STRING',
  'END_DOLLAR_QUOTED_STRING',
  'DECIMAL_DIGITS',
  'EXPONENT',
  'DIGIT',
  'LETTER',
  'DOLLAR_QUOTED_TAG',
  'UNICODE_LETTER',
  'HENT_START',
  'HENT_END',
  'ARRAY',
  'MAP',
  'STRUCT',
  'GT',
};

/// Symbols in `lib/src/lexer.dart`.
/// Lexer literals hidden behind a semantic predicate.
const Map<String, List<String>> _manualLexerLiterals = {
  'SHIFT_RIGHT': ['>>'],
  'SHIFT_RIGHT_UNSIGNED': ['>>>'],
};

const Set<String> _symbols = {
  '>>>',
  '>>',
  '<<',
  '<=>',
  '<=',
  '<>',
  '>=',
  '!=',
  '!',
  '==',
  '||',
  '|>',
  '::',
  '->',
  '=>',
  '<',
  '>',
  '=',
  '|',
  '&',
  '^',
  '~',
  '+',
  '-',
  '*',
  '/',
  '%',
  '(',
  ')',
  '[',
  ']',
  ',',
  '.',
  ';',
  ':',
  '?',
  "'",
};

Future<void> main(List<String> args) async {
  final check = args.contains('--check');
  final writeExpected = args.contains('--write-expected');
  if (check && writeExpected) {
    stderr.writeln('use either --check or --write-expected, not both');
    exitCode = 2;
    return;
  }
  final referenceDir = _arg(args, 'reference', _defaultReference);
  final out = _arg(args, 'out', _defaultOut);
  if ((check || writeExpected) &&
      (referenceDir != _defaultReference || out != _defaultOut)) {
    stderr.writeln(
      '--check and --write-expected require the default reference and out',
    );
    exitCode = 2;
    return;
  }
  _parserGrammar = '$referenceDir/grammar/SqlBaseParser.g4';
  _lexerGrammar = '$referenceDir/grammar/SqlBaseLexer.g4';
  _manifest = '$referenceDir/manifest.json';
  _output = '$out/grammar-matrix';
  final parserText = _stripComments(await File(_parserGrammar).readAsString());
  final lexerText = _stripComments(await File(_lexerGrammar).readAsString());
  final parserRules = _parserRules(parserText);
  final lexerRules = _lexerRules(lexerText);
  final testSource = await _testSource();

  final parserNames = {for (final rule in parserRules) rule.name};
  _attributeClasses(parserRules, parserNames);
  for (final rule in parserRules) {
    rule.outOfScope = rule.name == 'ansiNonReserved';
    rule.implemented = _implementedAlternatives[rule.name] ?? 0;
    // The default non-reserved list is handled keyword by keyword: every
    // alternative is accepted as an identifier.
    if (rule.name == 'nonReserved') {
      rule.implemented = rule.alternatives.length;
    }
    rule.partial =
        !rule.outOfScope &&
        (_subclausePartialRules.contains(rule.name) ||
            (rule.implemented > 0 &&
                rule.implemented < rule.alternatives.length));
    final keywords = _testKeywords[rule.name];
    rule.tested = keywords != null && keywords.any(testSource.contains);
  }

  final lexerNames = {for (final rule in lexerRules) rule.name};
  _attributeLexerClasses(parserRules, lexerRules, lexerNames);
  for (final rule in lexerRules) {
    final literals = [
      ..._literals(rule.body),
      ...?_manualLexerLiterals[rule.name],
    ];
    rule.literals.addAll(literals);
    if (rule.fragment) {
      rule.status = 'implemented';
      continue;
    }
    if (_implementedLexer.contains(rule.name)) {
      rule.status =
          testSource.toLowerCase().contains(rule.name.toLowerCase())
              ? 'tested'
              : 'implemented';
      continue;
    }
    final keyword =
        literals.isNotEmpty &&
        literals.every((literal) => RegExp(r'^[A-Za-z_]+$').hasMatch(literal));
    if (keyword) {
      rule.status =
          literals.any(
                (literal) =>
                    testSource.toLowerCase().contains(literal.toLowerCase()),
              )
              ? 'tested'
              : 'implemented';
      continue;
    }
    if (literals.isNotEmpty) {
      final supported = literals.where(_symbols.contains).length;
      rule.status =
          supported == literals.length
              ? 'implemented'
              : supported > 0
              ? 'partial'
              : 'missing';
      if (rule.status == 'implemented' && literals.any(testSource.contains)) {
        rule.status = 'tested';
      }
    }
  }

  final reference = _reference();
  final byClass = <String, Map<String, int>>{
    for (final label in _classLabels)
      label: {
        'rules': 0,
        'tested': 0,
        'implemented': 0,
        'partial': 0,
        'missing': 0,
      },
  };
  for (final rule in parserRules) {
    if (rule.outOfScope) continue;
    for (final label in rule.classes) {
      final row = byClass[label];
      if (row == null) continue;
      row['rules'] = row['rules']! + 1;
      row[rule.status] = (row[rule.status] ?? 0) + 1;
    }
  }

  final parserCounts = _statusCounts(parserRules.map((rule) => rule.status));
  final lexerCounts = _statusCounts(
    lexerRules.where((rule) => !rule.fragment).map((rule) => rule.status),
  );
  final document = <String, Object?>{
    'reference': reference,
    'parser': {
      'ruleCount': parserRules.length,
      'alternativeCount': parserRules.fold<int>(
        0,
        (sum, rule) => sum + rule.alternatives.length,
      ),
      'status': parserCounts,
      'byClass': byClass,
      'rules': [
        for (final rule in parserRules)
          {
            'name': rule.name,
            'line': rule.line,
            'alternatives': rule.alternatives.length,
            'implemented': rule.implemented,
            'status': rule.status,
            'classes': rule.classes.toList()..sort(),
          },
      ],
    },
    'lexer': {
      'ruleCount': lexerRules.length,
      'nonFragmentCount': lexerRules.where((rule) => !rule.fragment).length,
      'fragments': lexerRules.where((rule) => rule.fragment).length,
      'status': lexerCounts,
      'rules': [
        for (final rule in lexerRules)
          {
            'name': rule.name,
            'line': rule.line,
            'fragment': rule.fragment,
            'status': rule.status,
            'classes': rule.classes.toList()..sort(),
            'literals': rule.literals,
          },
      ],
    },
    'generatedBy': 'tool/grammar_matrix.dart',
  };
  await Directory('conformance/out').create(recursive: true);
  await File(
    '$_output.json',
  ).writeAsString('${const JsonEncoder.withIndent('  ').convert(document)}\n');
  final markdown = _markdown(parserRules, lexerRules, byClass);
  await File('$_output.md').writeAsString(markdown);
  stdout.writeln(
    'parser: ${parserRules.length} rules, '
    '${(document['parser']! as Map)['alternativeCount']} alternatives, '
    '$parserCounts',
  );
  stdout.writeln(
    'lexer: ${lexerRules.length} rules '
    '(${lexerRules.where((rule) => rule.fragment).length} fragments), '
    '$lexerCounts',
  );
  for (final entry in byClass.entries) {
    stdout.writeln('  ${entry.key.padRight(10)} ${entry.value}');
  }
  stdout.writeln('wrote $_output.json and .md');

  final summary = <String, Object?>{
    'reference': reference,
    'parser': {
      'ruleCount': parserRules.length,
      'alternativeCount':
          document['parser']! is Map
              ? (document['parser']! as Map)['alternativeCount']
              : null,
      'status': parserCounts,
      'byClass': byClass,
    },
    'lexer': {
      'ruleCount': lexerRules.length,
      'nonFragmentCount': lexerRules.where((rule) => !rule.fragment).length,
      'fragments': lexerRules.where((rule) => rule.fragment).length,
      'status': lexerCounts,
    },
  };
  if (check) {
    final expected = await _readExpected();
    if (expected == null) {
      exitCode = 1;
      return;
    }
    if (_sameJson(summary, expected['grammar'])) {
      stdout.writeln('summary matches $_expected (grammar)');
    } else {
      stderr.writeln('summary differs from $_expected (grammar)');
      exitCode = 1;
    }
  } else if (writeExpected) {
    final expected = await _readExpected() ?? <String, Object?>{};
    expected['grammar'] = summary;
    await File(_expected).writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(expected)}\n',
    );
    stdout.writeln('wrote $_expected (grammar)');
  }
}

const String _expected = 'conformance/expected.json';

Future<Map<String, Object?>?> _readExpected() async {
  final file = File(_expected);
  if (!file.existsSync()) {
    stderr.writeln('missing $_expected');
    return null;
  }
  final decoded = jsonDecode(await file.readAsString());
  return decoded is Map ? decoded.cast<String, Object?>() : null;
}

bool _sameJson(Object? left, Object? right) {
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final key in left.keys) {
      if (!right.containsKey(key) || !_sameJson(left[key], right[key])) {
        return false;
      }
    }
    return true;
  }
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (!_sameJson(left[i], right[i])) return false;
    }
    return true;
  }
  return left == right;
}

const List<String> _classLabels = [
  'select',
  'with',
  'ddl',
  'dml',
  'set',
  'describe',
  'other',
];

String _stripComments(String source) =>
    source.replaceAll(RegExp(r'//[^\n]*'), '');

List<ParserRule> _parserRules(String text) {
  final matches =
      RegExp(
        r'^([a-z][A-Za-z0-9_]*)[ \t\r\n]*:',
        multiLine: true,
      ).allMatches(text).toList();
  final rules = <ParserRule>[];
  for (var k = 0; k < matches.length; k++) {
    final match = matches[k];
    final end = k + 1 < matches.length ? matches[k + 1].start : text.length;
    final body =
        text
            .substring(match.end, end)
            .trim()
            .replaceFirst(RegExp(r';$'), '')
            .trim();
    rules.add(
      ParserRule(
        name: match.group(1)!,
        line: _lineAt(text, match.start),
        alternatives: _alternatives(body),
        body: body,
      ),
    );
  }
  return rules;
}

int _lineAt(String text, int offset) =>
    text.substring(0, offset).split('\n').length;

List<String> _alternatives(String body) {
  final alternatives = <String>[];
  var depth = 0;
  var start = 0;
  String? quote;
  for (var i = 0; i < body.length; i++) {
    final char = body[i];
    if (quote != null) {
      if (char == quote && body[i - 1] != '\\') quote = null;
      continue;
    }
    if (char == "'" || char == '"') {
      quote = char;
      continue;
    }
    if (char == '(' || char == '[' || char == '{') depth++;
    if (char == ')' || char == ']' || char == '}') depth--;
    if (char == '|' && depth == 0) {
      alternatives.add(body.substring(start, i).trim());
      start = i + 1;
    }
  }
  alternatives.add(body.substring(start).trim());
  return alternatives.where((alt) => alt.isNotEmpty).toList();
}

void _attributeClasses(List<ParserRule> rules, Set<String> names) {
  final byName = {for (final rule in rules) rule.name: rule};
  final statement = byName['statement'];
  if (statement == null) return;
  for (final alternative in statement.alternatives) {
    final classes = _statementClasses(alternative);
    var seeds = _references(alternative, names);
    if (alternative.trimLeft().startsWith('query')) {
      seeds = <String>{
        ..._references(byName['queryTerm']?.body ?? '', names),
        ..._references(byName['queryOrganization']?.body ?? '', names),
      };
      final withSeeds = _references(byName['ctes']?.body ?? '', names)
        ..add('ctes');
      _walk(byName, withSeeds, {'with'}, stopAt: const {'query'});
      if (classes.contains('select')) {
        _walk(byName, seeds, {'select'});
        for (final name in seeds) {
          byName[name]?.classes.add('select');
        }
        byName['query']?.classes.addAll({'select', 'with'});
      }
      continue;
    }
    _walk(byName, seeds, classes);
  }
}

Set<String> _statementClasses(String alternative) {
  final text = alternative.trimLeft();
  final first =
      RegExp(r'^[A-Za-z_]+').firstMatch(text)?.group(0)?.toUpperCase();
  if (first == 'QUERY' || text.startsWith('query')) return {'select', 'with'};
  if (text.contains('dmlStatementNoWith')) return {'dml'};
  if (first == 'CREATE' || first == 'ALTER' || first == 'DROP') return {'ddl'};
  if (first == 'SET') return {'set'};
  if (first == 'DESCRIBE' || first == 'SHOW') return {'describe'};
  return {'other'};
}

void _walk(
  Map<String, ParserRule> byName,
  Set<String> seeds,
  Set<String> classes, {
  Set<String> stopAt = const {},
}) {
  final queue = <String>[...seeds];
  final seen = <String>{};
  while (queue.isNotEmpty) {
    final name = queue.removeLast();
    if (!seen.add(name)) continue;
    final rule = byName[name];
    if (rule == null) continue;
    rule.classes.addAll(classes);
    if (stopAt.contains(name)) continue;
    queue.addAll(_references(rule.body, byName.keys.toSet()));
  }
}

Set<String> _references(String body, Set<String> names) {
  final cleaned = body
      .replaceAll(RegExp(r'\{[^}]*\}'), ' ')
      .replaceAll(RegExp(r'#[A-Za-z0-9_]+'), ' ')
      .replaceAll(RegExp(r"'[^']*'"), ' ');
  return {
    for (final match in RegExp(r'\b[a-z][A-Za-z0-9_]*\b').allMatches(cleaned))
      if (names.contains(match.group(0))) match.group(0)!,
  };
}

List<LexerRule> _lexerRules(String text) {
  final matches =
      RegExp(
        r'^(fragment[ \t]+)?([A-Z][A-Z0-9_]*)[ \t]*\n?[ \t]*:',
        multiLine: true,
      ).allMatches(text).toList();
  final rules = <LexerRule>[];
  for (var k = 0; k < matches.length; k++) {
    final match = matches[k];
    final end = k + 1 < matches.length ? matches[k + 1].start : text.length;
    final body =
        text
            .substring(match.end, end)
            .trim()
            .replaceFirst(RegExp(r';$'), '')
            .trim();
    rules.add(
      LexerRule(
        name: match.group(2)!,
        line: _lineAt(text, match.start),
        body: body,
        fragment: match.group(1) != null,
      ),
    );
  }
  return rules;
}

List<String> _literals(String body) {
  if (!RegExp(r"^(?:\s*'[^']*'\s*\|?)+$").hasMatch(body)) return const [];
  return [
    for (final match in RegExp(r"'([^']*)'").allMatches(body)) match.group(1)!,
  ];
}

void _attributeLexerClasses(
  List<ParserRule> parserRules,
  List<LexerRule> lexerRules,
  Set<String> lexerNames,
) {
  final byName = {for (final rule in lexerRules) rule.name: rule};
  for (final parserRule in parserRules) {
    for (final match in RegExp(
      r'\b[A-Z][A-Z0-9_]*\b',
    ).allMatches(parserRule.body)) {
      final token = match.group(0)!;
      byName[token]?.classes.addAll(parserRule.classes);
    }
  }
  for (final rule in lexerRules) {
    for (final match in RegExp(r'\b[A-Z][A-Z0-9_]*\b').allMatches(rule.body)) {
      final token = match.group(0)!;
      if (token == rule.name) continue;
      byName[token]?.classes.addAll(rule.classes);
    }
  }
}

Map<String, Object?> _reference() {
  final manifest = jsonDecode(File(_manifest).readAsStringSync()) as Map;
  final grammar = manifest['grammar'] as Map;
  return {
    'repository': manifest['repository'],
    'tag': manifest['tag'],
    'commit': manifest['commit'],
    'parserSha256': (grammar['SqlBaseParser.g4'] as Map)['sha256'],
    'lexerSha256': (grammar['SqlBaseLexer.g4'] as Map)['sha256'],
  };
}

Map<String, int> _statusCounts(Iterable<String> statuses) {
  final counts = <String, int>{
    'tested': 0,
    'implemented': 0,
    'partial': 0,
    'missing': 0,
    'out-of-scope': 0,
  };
  for (final status in statuses) {
    counts[status] = (counts[status] ?? 0) + 1;
  }
  return counts;
}

Future<String> _testSource() async {
  final buffer = StringBuffer();
  final directory = Directory('test');
  if (!directory.existsSync()) return '';
  await for (final entry in directory.list(recursive: true)) {
    if (entry is File && entry.path.endsWith('.dart')) {
      buffer.writeln(await entry.readAsString());
    }
  }
  return buffer.toString();
}

String _markdown(
  List<ParserRule> parserRules,
  List<LexerRule> lexerRules,
  Map<String, Map<String, int>> byClass,
) {
  final out = StringBuffer();
  out.writeln('## Parser rules');
  out.writeln();
  out.writeln('| Rule | Alts | Impl | Status | Classes |');
  out.writeln('|---|---:|---:|---|---|');
  for (final rule in parserRules) {
    out.writeln(
      '| `${rule.name}` | ${rule.alternatives.length} | '
      '${rule.implemented} | ${rule.status} | '
      '${(rule.classes.toList()..sort()).join(', ')} |',
    );
  }
  out.writeln();
  out.writeln('## Parser coverage by class');
  out.writeln();
  out.writeln('| Class | Rules | Tested | Implemented | Partial | Missing |');
  out.writeln('|---|---:|---:|---:|---:|---:|');
  for (final entry in byClass.entries) {
    out.writeln(
      '| ${entry.key} | ${entry.value['rules']} | ${entry.value['tested']} | '
      '${entry.value['implemented']} | ${entry.value['partial']} | '
      '${entry.value['missing']} |',
    );
  }
  out.writeln();
  out.writeln('## Lexer rules');
  out.writeln();
  out.writeln('| Rule | Status | Classes | Literals |');
  out.writeln('|---|---|---|---|');
  for (final rule in lexerRules) {
    final literals = rule.literals.isEmpty ? '' : rule.literals.join(', ');
    out.writeln(
      '| `${rule.name}` | ${rule.status} | '
      '${(rule.classes.toList()..sort()).join(', ')} | $literals |',
    );
  }
  return out.toString();
}
