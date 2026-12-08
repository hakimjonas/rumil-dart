/// Token and syntax-node alphabets for the Spark SQL grammar.
///
/// The alphabets are declared as enums, following the per-language pattern
/// described in `package:rumil/src/green_node.dart`: a grammar owns its
/// token kinds and syntax-node kinds, and the substrate stays unaware of
/// SQL. [SqlGreen] and [SqlRed] are the corresponding type aliases.
library;

import 'package:rumil/rumil.dart';

/// Terminal and trivia kinds produced by the SQL lexer.
///
/// Keywords are not members. Spark's `nonReserved` rule makes most keywords
/// legal identifiers, so a word's role is decided by the parser position
/// that consumes it, not by the lexer. A bare word consumed as a keyword
/// carries [keyword]; the same text consumed as a name carries [identifier].
enum SqlTok {
  /// A run of Unicode whitespace (the `WS` character set in
  /// `SqlBaseLexer.g4`).
  ws,

  /// A `-- ...` comment, including the terminating newline when present.
  lineComment,

  /// A `/* ... */` comment. A `/*+ ... */` hint is not a comment; it carries
  /// [hentStart] and [hentEnd].
  blockComment,

  /// `/*+`, the opening token of a hint.
  hentStart,

  /// `*/`, the closing token of a hint.
  hentEnd,

  /// A bare word consumed in keyword position.
  keyword,

  /// An identifier: unquoted, backtick-quoted, or double-quoted.
  identifier,

  /// A string literal. The green text is the raw source, quotes included.
  string,

  /// `$tag$`, the opening delimiter of a code literal.
  beginDollarQuotedString,

  /// The body of a code literal.
  dollarQuotedStringBody,

  /// `$tag$`, the closing delimiter of a code literal.
  endDollarQuotedString,

  /// An integer, decimal, or exponent numeric literal.
  number,

  /// `+`
  plus,

  /// `-`
  minus,

  /// `*`, used both as a multiplication operator and as a select-list star.
  star,

  /// `/`
  slash,

  /// `%`
  percent,

  /// `~`
  tilde,

  /// `||`, string concatenation.
  concat,

  /// `&`
  amp,

  /// `^`
  caret,

  /// `|`
  pipe,

  /// `|>`, the operator pipe token.
  operatorPipe,

  /// `=`
  eq,

  /// `->`, the lambda arrow.
  arrow,

  /// `=>`, the named-argument arrow.
  fatArrow,

  /// `!=` or `<>`
  neq,

  /// `!`, the legacy prefix negation. `!=` is one token; a bare `!` is this.
  bang,

  /// `<=>`, the null-safe equality operator.
  nullSafeEq,

  /// `<`
  lt,

  /// `<=`
  lteq,

  /// `<<`
  shiftLeft,

  /// `>>`
  shiftRight,

  /// `>>>`
  shiftRightUnsigned,

  /// `>`
  gt,

  /// `>=`
  gteq,

  /// `(`
  lparen,

  /// `)`
  rparen,

  /// `[`
  lbracket,

  /// `]`
  rbracket,

  /// `,`
  comma,

  /// `.`
  dot,

  /// `;`
  semicolon,

  /// `:`, the semi-structured path separator. `::` is [doubleColon].
  colon,

  /// `?`, a positional parameter marker.
  question,

  /// `::`
  doubleColon,

  /// Uninterpreted text in a `SET` configuration body. Produced by the parser
  /// only; [tokenizeSql] never emits it.
  raw,

  /// Text skipped by panic-mode recovery. Never produced on a `Success`.
  error,

  /// End of input. Zero-width; carries the trivia that precedes it.
  eof,
}

/// Syntax-node kinds produced by the SQL parser.
///
/// [token] is the one uniform leaf wrapper: its children are the trivia that
/// precedes a lexeme followed by the significant token itself, which is
/// always the last child. Every other kind is a grammar node.
enum SqlSyn {
  /// Root of one statement. Children: statement, optional `;`, EOF token.
  document,

  /// A `CREATE TABLE` or `CREATE VIEW` statement.
  ddl,

  /// `CREATE TABLE ...`.
  createTable,

  /// `CREATE INDEX ...`.
  createIndex,

  /// The free-order `createTableClauses*` loop.
  createTableClauses,

  /// A statement handled by the extra statement grammar.
  extraStatement,

  /// `CREATE TABLE name LIKE source ...`.
  createTableLike,

  /// `CREATE [OR REPLACE] [GLOBAL] [TEMPORARY] VIEW ...`.
  createView,

  /// `CREATE SCHEMA|DATABASE ...`.
  createSchema,

  /// `CREATE [OR REPLACE] [GLOBAL] TEMPORARY VIEW ... USING provider`.
  createTempView,

  /// A `DROP` statement.
  drop,

  /// A DML statement.
  dml,

  /// `INSERT INTO ... REPLACE WHERE|ON ...` or `REPLACE USING (...)`.
  insertReplace,

  /// `REPLACE WHERE|ON condition` in an [insertReplace].
  insertReplaceCondition,

  /// `REPLACE USING (col, ...)` in an [insertReplace].
  insertReplaceUsing,

  /// `INSERT OVERWRITE [LOCAL] DIRECTORY ...`.
  insertDirectory,

  /// `WITH SCHEMA EVOLUTION` on an INSERT or MERGE.
  schemaEvolution,

  /// `STORED AS fileFormat` or `STORED BY storageHandler`.
  createFileFormat,

  /// `INPUTFORMAT '...' OUTPUTFORMAT '...'` or a generic format name.
  fileFormat,

  /// `'handler' [WITH SERDEPROPERTIES (...)]`.
  storageHandler,

  /// `OPTIONS (property, ...)` on an INSERT DIRECTORY.
  optionsValues,

  /// A multi-insert: `[WITH ctes] FROM relation (INSERT INTO ...)+`.
  multiInsert,

  /// One `INSERT INTO ... fromStatementBody` branch of a [multiInsert].
  multiInsertBody,

  /// A `DESCRIBE`/`DESC` or `SHOW` statement.
  metadata,

  /// `DESCRIBE|DESC [TABLE] [EXTENDED|FORMATTED] name ...`.
  describeRelation,

  /// `DESCRIBE|DESC [QUERY] query`.
  describeQuery,

  /// `DESCRIBE|DESC FUNCTION [EXTENDED] name`.
  describeFunction,

  /// The function name of a [describeFunction].
  describeFunctionName,

  /// `DESCRIBE|DESC (SCHEMA|DATABASE|NAMESPACE) [EXTENDED] name`.
  describeNamespace,

  /// The optional column name after a describe relation.
  describeColName,

  /// The optional `AS JSON` suffix of a describe relation.
  describeAsJson,

  /// `SHOW TABLES ...`.
  showTables,

  /// `SHOW COLUMNS ...`.
  showColumns,

  /// `SHOW CREATE TABLE ...`.
  showCreateTable,

  /// `SHOW VIEWS ...`.
  showViews,

  /// `SHOW TABLE EXTENDED ...`.
  showTableExtended,

  /// `SHOW PARTITIONS name [PARTITION (...)]`.
  showPartitions,

  /// `SHOW CURRENT (SCHEMA|DATABASE|NAMESPACE)`.
  showCurrentNamespace,

  /// `SHOW (NAMESPACES|DATABASES|SCHEMAS) ...`.
  showNamespaces,

  /// `SHOW TBLPROPERTIES ...`.
  showTblProperties,

  /// The `(key)` after a [showTblProperties].
  showTblPropertiesKey,

  /// The table name of a SHOW statement.
  showName,

  /// The `IN|FROM name` namespace of a SHOW statement.
  showNamespace,

  /// The `LIKE? 'pattern'` of a SHOW statement.
  showPattern,

  /// A `DECLARE` variable statement.
  declare,

  /// The `(DEFAULT | =) expression` initializer of a [declare].
  declareDefault,

  /// A `USE` statement.
  use,

  /// An `EXPLAIN` statement.
  explain,

  /// A `TRUNCATE TABLE` statement.
  truncate,

  /// A `RESET` statement.
  reset,

  /// The raw key after the `RESET` keyword.
  resetBody,

  /// A `REFRESH TABLE`, `REFRESH FUNCTION`, or `REFRESH <resource>` statement.
  refresh,

  /// The raw resource text after the `REFRESH` keyword.
  refreshResource,

  /// A `CACHE TABLE` statement.
  cacheTable,

  /// An `UNCACHE TABLE` statement.
  uncacheTable,

  /// A `CLEAR CACHE` statement.
  clearCache,

  /// A `MSCK REPAIR TABLE` or `REPAIR TABLE` statement.
  repair,

  /// An `EXECUTE IMMEDIATE` statement.
  executeImmediate,

  /// The `INTO name, ...` clause of an [executeImmediate].
  executeImmediateInto,

  /// The `USING (...)` clause of an [executeImmediate].
  executeImmediateUsing,

  /// The argument list of an [executeImmediateUsing].
  executeImmediateArguments,

  /// A `STREAM ...` relation.
  streamRelation,

  /// An `identifierReference CHANGES FROM ...` relation.
  changelogRelation,

  /// A `FOR? ... AS OF ...` temporal clause.
  temporalClause,

  /// A `CHANGES FROM ...` changes clause.
  changesClause,

  /// A `CHANGES [FROM ...]` streaming changes clause.
  streamChangesClause,

  /// A `WATERMARK expression DELAY OF interval` clause.
  watermarkClause,

  /// An `IDENTIFIED BY name` clause.
  identifiedByClause,

  /// A `WITH (property, ...)` relation options clause.
  relationOptions,

  /// An `INTEGER_VALUE` or `stringLit` version.
  version,

  /// A table function call without its trailing clauses.
  tableFunctionCall,

  /// An `ANALYZE TABLE` statement.
  analyze,

  /// The statistics scope of an [analyze].
  analyzeScope,

  /// A `COMMENT ON` statement.
  comment,

  /// The `IS` comment value of a [comment].
  commentValue,

  /// A `SET` statement.
  setStatement,

  /// `SET key[=value]`, bare `SET`, or `SET -v`.
  setConfig,

  /// The raw text after the `SET` keyword in a [setConfig].
  setConfigBody,

  /// `SET VARIABLE|VAR name = value, ...`.
  setVariable,

  /// The comma-separated assignments of a [setVariable].
  setAssignmentList,

  /// One `name = expression` in a [setAssignmentList].
  setAssignment,

  /// The `(name, ...)` targets of a row-assignment [setVariable].
  setVariableTargets,

  /// `SET PATH = element, ...`.
  setPath,

  /// One path element of a [setPath]: a shortcut or a multipart name.
  setPathElement,

  /// `SET TIME ZONE zone`.
  setTimeZone,

  /// `BY NAME` on an `INSERT`.
  byName,

  /// `DELETE FROM name [WHERE expression]`.
  deleteFromTable,

  /// `UPDATE name SET col = expression, ... [WHERE expression]`.
  updateTable,

  /// The comma-separated assignments of an [updateTable] or a merge action.
  assignmentList,

  /// One `col = expression` in an [assignmentList].
  assignment,

  /// `MERGE INTO target USING source ON condition WHEN ...`.
  mergeIntoTable,

  /// The `USING` source of a [mergeIntoTable]: a name or a parenthesized query.
  mergeSource,

  /// The `ON` condition of a [mergeIntoTable].
  mergeOn,

  /// One `WHEN MATCHED [AND expression] THEN action` clause.
  mergeMatchedClause,

  /// One `WHEN NOT MATCHED [AND expression] THEN action` clause.
  mergeNotMatchedClause,

  /// One `WHEN NOT MATCHED BY SOURCE [AND expression] THEN action` clause.
  mergeNotMatchedBySourceClause,

  /// The action after `THEN` in a merge clause.
  mergeAction,

  /// The `(col, ...)` insert columns of a merge action.
  mergeInsertColumns,

  /// One name in a view column list, with an optional `COMMENT`.
  viewColumn,

  /// `USING name` on a `CREATE TABLE`.
  tableProvider,

  /// `LOCATION '...'` on a `CREATE TABLE`.
  locationSpec,

  /// `WITH SCHEMA (BINDING | COMPENSATION | EVOLUTION | TYPE EVOLUTION)`.
  schemaBinding,

  /// `DEFAULT COLLATION name`.
  collationSpec,

  /// `TBLPROPERTIES (...)`.
  tblProperties,

  /// `WITH (DBPROPERTIES | PROPERTIES) (...)` on a `CREATE SCHEMA|DATABASE`.
  namespaceProperties,

  /// `CREATE [OR REPLACE] [TEMPORARY] FUNCTION ...`.
  createFunction,

  /// One SQL UDF parameter.
  functionParameter,

  /// One `NOT NULL`, `DEFAULT expr`, or `COMMENT '...'` parameter option.
  functionParameterOption,

  /// The `RETURNS ...` clause of a SQL UDF.
  functionReturns,

  /// `RETURNS TABLE (...)`.
  functionTableReturns,

  /// One routine characteristic (`LANGUAGE`, `DETERMINISTIC`, ...).
  routineCharacteristic,

  /// One `USING resource` entry on the `AS 'class'` form.
  functionResource,

  /// `ALTER TABLE ...`.
  alterTable,

  /// `ALTER VIEW ...`.
  alterView,

  /// `ALTER SCHEMA|DATABASE ...`.
  alterSchema,

  /// `RENAME TO newName` on an ALTER.
  alterRenameTable,

  /// `RENAME COLUMN old TO new` on an ALTER.
  alterRenameColumn,

  /// One `name action, ...` entry of an ALTER/CHANGE COLUMN clause.
  alterColumnAction,

  /// The action of one [SqlSyn.alterColumnAction].
  alterColumnActionValue,

  /// The comma-separated `ALTER|CHANGE COLUMN` action list.
  alterColumnActions,

  /// `ADD COLUMN|COLUMNS ...` on an ALTER TABLE.
  alterAddColumns,

  /// One `name type [descriptor]` on `ADD COLUMN`.
  alterColumnDefinition,

  /// A `NOT NULL` descriptor on an added column.
  alterColumnOption,

  /// A `DEFAULT expression` descriptor on an added column.
  alterColumnDefault,

  /// A `DEFAULT expression` on a table column.
  columnDefault,

  /// `DROP COLUMN|COLUMNS ...` on an ALTER TABLE.
  alterDropColumns,

  /// `ADD [IF NOT EXISTS] PARTITION ...` on an ALTER TABLE.
  alterAddPartition,

  /// `RENAME TO PARTITION` on an ALTER TABLE.
  alterRenamePartition,

  /// `SET TBLPROPERTIES (...)` on an ALTER.
  alterSetProperties,

  /// `UNSET TBLPROPERTIES (...)` on an ALTER.
  alterUnsetProperties,

  /// `SET LOCATION '...'` on an ALTER.
  alterSetLocation,

  /// `SET SERDE` or `SET SERDEPROPERTIES` on an ALTER TABLE.
  alterSetSerde,

  /// `DEFAULT COLLATION name` on an ALTER SCHEMA.
  alterSetCollation,

  /// `ALTER VIEW name AS? query`.
  alterViewQuery,

  /// `ALTER VIEW name WITH SCHEMA ...`.
  alterViewSchema,

  /// `FIRST` or `AFTER name` on an ALTER column.
  columnPosition,

  /// `PARTITION (name = value, ...)`.
  partitionSpec,

  /// One `name [= value]` in a partition spec.
  partitionValue,

  /// A partition spec with an optional `LOCATION '...'`.
  partitionSpecLocation,

  /// `OPTIONS (...)` on a `CREATE TABLE`.
  optionsClause,

  /// `PARTITIONED BY (...)` on a `CREATE TABLE`.
  partitionBy,

  /// One partition field: a typed column or an identity/transform name.
  partitionColumn,

  /// An identity or `name(args)` partition transform.
  partitionTransform,

  /// `name(argument, ...)` in a partition transform.
  applyTransform,

  /// One `qualifiedName` or `constant` argument of an apply transform.
  transformArgument,

  /// `CLUSTER BY (name, ...)` on a `CREATE TABLE`.
  clusterBySpec,

  /// `SKEWED BY (columns) ON (values) [STORED AS DIRECTORIES]`.
  skewSpec,

  /// `(constant, ...)` in a `SKEWED BY ... ON` clause.
  constantList,

  /// `((constant, ...), ...)` in a `SKEWED BY ... ON` clause.
  nestedConstantList,

  /// `CLUSTERED BY (...) [SORTED BY (...)] INTO n BUCKETS`.
  bucketSpec,

  /// One `name [ASC|DESC]` in the bucket `SORTED BY` list.
  bucketSort,

  /// One lexeme: leading trivia children, then the significant token.
  token,

  /// A query: a query body and the query-level organization.
  query,

  /// The query-level `ORDER BY` and `LIMIT` clauses.
  queryOrganization,

  /// A set operation: left body, operator, optional quantifier, right body.
  setOperation,

  /// `TABLE name` as a query primary.
  tableQuery,

  /// A parenthesized query used as a set-operation operand.
  parenQuery,

  /// A query body followed by an operator pipe right side.
  pipe,

  /// The SELECT right side of a pipe.
  pipeSelect,

  /// The EXTEND right side of a pipe.
  pipeExtend,

  /// The SET right side of a pipe.
  pipeSet,

  /// One `name = expression` pipe assignment.
  pipeAssignment,

  /// The DROP right side of a pipe.
  pipeDrop,

  /// The AS right side of a pipe.
  pipeAlias,

  /// The AGGREGATE right side of a pipe.
  pipeAggregate,

  /// One named expression in a pipe aggregate group by.
  pipeNamed,

  /// A pipe set operation, kept as written and lowered to SqlSetOperation.
  pipeSetOperation,

  /// A SELECT body: select clause, then the optional clauses in source order.
  statement,

  /// A TRANSFORM, MAP, or REDUCE query body.
  transform,

  /// `FROM fromClause fromStatementBody*`, the FROM-first query form.
  fromStatement,

  /// A select body inside a `FROM` statement.
  fromSelectBody,

  /// A transform body inside a `FROM` statement.
  fromTransformBody,

  /// `LATERAL VIEW [OUTER] generator(...) alias [AS columns]`.
  lateralView,

  /// `TABLESAMPLE (method) [REPEATABLE (seed)]`.
  sample,

  /// `REPEATABLE (seed)` on a table sample.
  sampleRepeatable,

  /// `[MINUS] number PERCENT` in a table sample.
  samplePercent,

  /// `expression ROWS` in a table sample.
  sampleRows,

  /// `BUCKET n OUT OF n [ON ...]` in a table sample.
  sampleBucket,

  /// A byte-length expression in a table sample.
  sampleBytes,

  /// `ON column` or `ON function()` on a bucket sample.
  sampleOn,

  /// The transform clause: kind, expressions, formats, script, and output.
  transformClause,

  /// The head of a transform clause: `SELECT TRANSFORM (...)`, `MAP ...`, or
  /// `REDUCE ...`.
  transformHead,

  /// The comma-separated expression list inside a transform head.
  transformExpressions,

  /// `USING 'script'`.
  transformUsing,

  /// `RECORDWRITER '...'`.
  transformRecordWriter,

  /// `RECORDREADER '...'`.
  transformRecordReader,

  /// The optional `AS` output list of a transform clause.
  transformOutput,

  /// `ROW FORMAT SERDE '...' [WITH SERDEPROPERTIES (...)]`.
  rowFormatSerde,

  /// `ROW FORMAT DELIMITED` and its optional delimiter clauses.
  rowFormatDelimited,

  /// One delimiter clause in a `ROW FORMAT DELIMITED`.
  rowFormatOption,

  /// `(property, ...)` in a `WITH SERDEPROPERTIES` clause.
  propertyList,

  /// One `key=value` or `key value` serde property.
  property,

  /// A dotted or quoted serde property key.
  propertyKey,

  /// `name, name, ...` in a transform output.
  identifierSeq,

  /// `name type, ...` in a transform output.
  colTypeList,

  /// One `name type [NOT NULL] [COMMENT '...']` output column.
  colType,

  /// `tableElement (',' tableElement)*` in a `CREATE TABLE`.
  tableElementList,

  /// One table element: a table constraint or a column definition.
  tableElement,

  /// `(CONSTRAINT name)? columnConstraint characteristic*`.
  columnConstraintDefinition,

  /// One column constraint: check, unique, or references.
  columnConstraint,

  /// `CHECK (expression)`.
  checkConstraint,

  /// `UNIQUE` or `PRIMARY KEY`.
  uniqueSpec,

  /// `REFERENCES name [(columns)]`.
  referenceSpec,

  /// One enforced or rely characteristic.
  constraintCharacteristic,

  /// `ENFORCED` or `NOT ENFORCED`.
  enforcedCharacteristic,

  /// `RELY` or `NORELY`.
  relyCharacteristic,

  /// `(CONSTRAINT name)? tableConstraint characteristic*`.
  tableConstraintDefinition,

  /// One table constraint: check, unique, or foreign key.
  tableConstraint,

  /// `(UNIQUE|PRIMARY KEY) (columns)`.
  uniqueConstraint,

  /// `FOREIGN KEY (columns) REFERENCES ...`.
  foreignKeyConstraint,

  /// `GENERATED ALWAYS AS (expression)`.
  generatedColumn,

  /// `GENERATED (ALWAYS|BY DEFAULT) AS IDENTITY [(options)]`.
  identityColumn,

  /// `(sequenceGeneratorOption*)` after `AS IDENTITY`.
  identityColSpec,

  /// `START WITH value` or `INCREMENT BY value`.
  sequenceGeneratorOption,

  /// The value of a sequence generator option.
  sequenceGeneratorStartOrStep,

  /// One `name type descriptor*` on `ADD COLUMN`.
  qualifiedColTypeWithPosition,

  /// `qualifiedColTypeWithPosition (',' ...)*`.
  qualifiedColTypeWithPositionList,

  /// One `NOT NULL`, `DEFAULT`, `COMMENT`, or `FIRST|AFTER` descriptor.
  colDefinitionDescriptorWithPosition,

  /// `(expressionProperty, ...)` in `OPTIONS (...)`.
  expressionPropertyList,

  /// `key = expression` or `key expression`.
  expressionProperty,

  /// `multipartIdentifier (OPTIONS (...))?` in a `CREATE INDEX` column list.
  multipartIdentifierProperty,

  /// `multipartIdentifierProperty (',' ...)*`.
  multipartIdentifierPropertyList,

  /// `BEGIN_DOLLAR_QUOTED_STRING body+ END_DOLLAR_QUOTED_STRING`.
  codeLiteral,

  /// `SELECT [DISTINCT] item, item, ...`
  selectClause,

  /// `/*+ hintStatement (COMMA? hintStatement)* */`.
  hint,

  /// One `name` or `name(primaryExpression, ...)` inside a [hint].
  hintStatement,

  /// One select item: `*`, `qualifier.*`, or an expression with an optional
  /// alias.
  selectItem,

  /// `FROM relation`
  fromClause,

  /// A relation: a dotted table name or a parenthesized query, with an
  /// optional alias.
  relation,

  /// One or more relations separated by commas in a FROM clause.
  relationList,

  /// A relation primary: table, subquery, parenthesized relation, inline
  /// table, or table function.
  relationPrimary,

  /// A join: join type keywords, JOIN, right relation, and criteria.
  join,

  /// The join type keywords, possibly empty.
  joinType,

  /// `ON expr` or `USING (name, ...)`.
  joinCriteria,

  /// `VALUES (...), (...)` used as a relation.
  inlineTable,

  /// One row of an inline table: parenthesized expressions or one expression.
  inlineRow,

  /// A table-valued function call used as a relation.
  tableFunction,

  /// A table alias with an optional column list.
  tableAlias,

  /// `AS (name, ...)` on an inline table, with no table name.
  inlineTableAlias,

  /// Parenthesized identifiers used by a table alias or `USING`.
  columnList,

  /// `WHERE expr`
  whereClause,

  /// `GROUP BY item, item, ...`
  groupByClause,

  /// One plain GROUP BY item: an expression with an optional alias.
  groupingExpression,

  /// `ROLLUP(...)`, `CUBE(...)`, or `GROUPING SETS (...)`.
  groupingAnalytics,

  /// One element of a `GROUPING SETS` list: a grouping set or nested
  /// analytics.
  groupingElement,

  /// `(expr, ...)` or one bare expression in a grouping-analytics position.
  groupingSet,

  /// The suffix after an all-plain item list: `WITH ROLLUP`, `WITH CUBE`, or
  /// `GROUPING SETS (...)`.
  groupingSuffix,

  /// `HAVING expr`
  havingClause,

  /// `QUALIFY booleanExpression`
  qualifyClause,

  /// `ORDER BY sortItem, sortItem, ...`
  orderByClause,

  /// `CLUSTER BY expression, ...`
  clusterByClause,

  /// `DISTRIBUTE BY expression, ...`
  distributeByClause,

  /// `SORT BY sortItem, ...`
  sortByClause,

  /// One `ORDER BY` element: an expression, an optional direction, and an
  /// optional `NULLS FIRST | LAST`.
  sortItem,

  /// `NULLS FIRST` or `NULLS LAST`.
  nullsOrdering,

  /// `LIMIT expr`
  limitClause,

  /// `OFFSET expr`
  offsetClause,

  /// `AS (name, ...)` on a select item.
  aliasList,

  /// `APPROX|EXACT NEAREST [k] BY DISTANCE|SIMILARITY expression`.
  nearestByClause,

  /// `TRIM(... FROM ...)`.
  trimExpr,

  /// `SUBSTRING|SUBSTR(... FROM ... [FOR ...])`.
  substringExpr,

  /// `OVERLAY(... PLACING ... FROM ... [FOR ...])`.
  overlayExpr,

  /// `POSITION(... IN ...)`.
  positionExpr,

  /// `STRUCT(...)`.
  structExpr,

  /// One `STRUCT(...)` argument.
  structArgument,

  /// `IGNORE NULLS` or `RESPECT NULLS` on a function call.
  nullsSuffix,

  /// `TABLE(table) ...` as a table-function argument.
  tableArgument,

  /// The partition/order/single-partition clause on a table argument.
  tableArgumentPartitioning,

  /// `PARTITION BY ...` or `DISTRIBUTE BY ...` on a table argument.
  tableArgumentPartitionBy,

  /// `ORDER BY ...` or `SORT BY ...` on a table argument.
  tableArgumentOrderBy,

  /// `WITH name AS (query), ...` before a query.
  ctes,

  /// One `name [(columns)] AS (query)` CTE definition.
  namedQuery,

  /// A dotted name: identifiers separated by `.`.
  qualifiedName,

  /// A comma-separated list of multipart identifiers.
  multipartIdentifierList,

  /// An alias: `AS name` or a bare name.
  alias,

  /// `*` or `qualifier.*`, with an optional `EXCEPT (...)` clause.
  starExpr,

  /// `EXCEPT (name, ...)` on a star.
  exceptClause,

  /// `( expr )`
  parenExpr,

  /// `( item, item, ... )` with two or more items.
  rowConstructor,

  /// One named expression: an expression with an optional alias.
  namedExpression,

  /// `PIVOT ( aggregates FOR columns IN (values) ) [alias]`.
  pivotClause,

  /// The `FOR` column list of a pivot: one identifier or `(identifier, ...)`.
  pivotColumn,

  /// One pivot value: an expression with an optional alias.
  pivotValue,

  /// `UNPIVOT [INCLUDE | EXCLUDE NULLS] ( operator ) [alias]`.
  unpivotClause,

  /// `INCLUDE NULLS` or `EXCLUDE NULLS`.
  unpivotNullClause,

  /// `value FOR name IN (columns)`.
  unpivotSingleValueColumnClause,

  /// `(value, ...) FOR name IN ((column, ...), ...)`.
  unpivotMultiValueColumnClause,

  /// One parenthesised column tuple of a multi-value unpivot.
  unpivotColumnSet,

  /// One unpivoted column with an optional alias.
  unpivotColumnAndAlias,

  /// A single-value unpivot value column.
  unpivotValueColumn,

  /// A single-value unpivot name column.
  unpivotNameColumn,

  /// An unpivoted column: a dotted name.
  unpivotColumn,

  /// A prefix operator and its operand.
  unaryExpr,

  /// A binary operator and its two operands.
  binaryExpr,

  /// `expr IS [NOT] NULL`
  isNullExpr,

  /// `expr [NOT] BETWEEN lower AND upper`
  betweenExpr,

  /// `expr [NOT] IN (item, ...)`
  inExpr,

  /// `expr [NOT] LIKE pattern`
  likeExpr,

  /// `expr [NOT] LIKE|ILIKE (ANY|SOME|ALL) (value, ...)`
  quantifiedLikeExpr,

  /// `expr [NOT] RLIKE pattern`
  rlikeExpr,

  /// `expr IS [NOT] TRUE|FALSE|UNKNOWN`
  isBooleanExpr,

  /// `expr IS [NOT] DISTINCT FROM right`
  isDistinctExpr,

  /// `CASE ... END`
  caseExpr,

  /// `EXISTS (query)`
  existsExpr,

  /// `expr [NOT] IN (query)`
  inSubquery,

  /// `(query)` in an expression position.
  scalarSubquery,

  /// `WHEN condition THEN result`
  whenClause,

  /// `ELSE result`
  elseClause,

  /// `CAST ( expr AS type )` or `expr :: type`
  castExpr,

  /// `EXTRACT ( field FROM source )`
  extractExpr,

  /// `expr COLLATE name`
  collateExpr,

  /// `base[index]`
  subscript,

  /// `base.field` on a computed base.
  dereference,

  /// `base : path`, the semi-structured extraction.
  semiStructuredExtract,

  /// The JSON-like path of a semi-structured extraction.
  semiStructuredPath,

  /// `x -> body` or `(x, y, ...) -> body`.
  lambda,

  /// One lambda parameter or named-argument key: an identifier or
  /// `IDENTIFIER('...')`.
  identifierName,

  /// `IDENTIFIER(expression)` used as a function name.
  identifierLiteName,

  /// A function call whose name is an [identifierLiteName].
  identifierLiteCall,

  /// A type name with optional numeric parameters.
  typeName,

  /// One `STRUCT` field: a required name, a type, and optional `NOT NULL`
  /// (or `! NULL`) and `COMMENT`.
  complexColType,

  /// `COMMENT '...'` on a struct field.
  commentSpec,

  /// A function call with optional `DISTINCT`, arguments, and window.
  functionCall,

  /// The parenthesized argument list of a function call.
  functionArgs,

  /// `name => value` in a function-call or table-function argument list.
  namedArgument,

  /// `WITHIN GROUP (ORDER BY sortItem, ...)`.
  withinGroupClause,

  /// `FILTER (WHERE expr)`.
  filterClause,

  /// `OVER ...`: a reference or a definition.
  windowSpec,

  /// A bare or parenthesised window name.
  windowReference,

  /// `( [PARTITION BY ...] [ORDER BY ...] [frame] )`.
  windowDefinition,

  /// `PARTITION|DISTRIBUTE|CLUSTER BY expr, ...`
  windowPartitionBy,

  /// `ORDER|SORT BY sortItem, ...`
  windowOrderBy,

  /// `ROWS|RANGE bound [BETWEEN bound AND bound]`.
  windowFrame,

  /// One frame bound.
  frameBound,

  /// A decoded window name, from an identifier or `IDENTIFIER('...')`.
  windowName,

  /// `WINDOW name AS spec, ...`
  windowClause,

  /// One `name AS spec` entry.
  namedWindow,

  /// A numeric literal.
  numberLiteral,

  /// A string literal.
  stringLiteral,

  /// One string literal or parameter marker (no coalescing).
  singleStringLit,

  /// `INTEGER_VALUE` or a parameter marker.
  integerValue,

  /// `?`, a positional parameter marker.
  parameterMarker,

  /// `:name`, a named parameter marker.
  namedParameterMarker,

  /// `NULL`
  nullLiteral,

  /// `TRUE` or `FALSE`
  booleanLiteral,

  /// `DATE '...'`, `TIME '...'`, `TIMESTAMP '...'`, `TIMESTAMP_NTZ '...'`,
  /// or `TIMESTAMP_LTZ '...'`.
  typedLiteral,

  /// `INTERVAL ...`
  intervalLiteral,

  /// One or more `intervalValue unit` pairs.
  intervalMulti,

  /// `intervalValue from TO to`.
  intervalRange,

  /// One `intervalValue unit` pair.
  intervalPart,

  /// An optional sign and one numeric or string interval value.
  intervalValue,
}

/// A lossless green tree over the SQL alphabets.
typedef SqlGreen = GreenNode<SqlTok, SqlSyn>;

/// A position-aware view over a [SqlGreen].
typedef SqlRed = RedTree<SqlTok, SqlSyn>;

/// Compose child parsers into a [GreenTree] of [kind], splicing their lists.
///
/// This is `treeOf` from `package:rumil/resilient.dart` with one difference:
/// each part produces a *list* of greens rather than exactly one, so a part
/// can contribute zero children (an absent optional clause), one child, or
/// many (a separated list). `treeOf`'s one-green-per-part contract would
/// need an empty wrapper node for every absent clause, which a syntax tree
/// should not carry.
///
/// The accumulator is created inside [defer], so each run collects into a
/// fresh list.
Parser<ParseError, GreenNode<SqlTok, SqlSyn>> sqlNode(
  SqlSyn kind,
  List<Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>>> parts,
) => greenSeq(
  parts,
).map((children) => GreenTree<SqlTok, SqlSyn>(kind, children));

/// Compose child parsers into one flat list of greens, in order.
Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> greenSeq(
  List<Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>>> parts,
) => defer(() {
  final collected = <GreenNode<SqlTok, SqlSyn>>[];
  Parser<ParseError, void> chain = succeed<ParseError, void>(null);
  for (final part in parts) {
    chain = chain.thenSkip(part.map<void>(collected.addAll));
  }
  return chain.map((_) => List<GreenNode<SqlTok, SqlSyn>>.of(collected));
});

/// Zero or more occurrences of a list-producing [part], spliced flat.
Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> manyParts(
  Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> part,
) => part.many.map(
  (lists) => <GreenNode<SqlTok, SqlSyn>>[for (final list in lists) ...list],
);

/// Two parsers' greens as a two-element list, for [greenSeq] parts.
Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> pairParts(
  Parser<ParseError, GreenNode<SqlTok, SqlSyn>> first,
  Parser<ParseError, GreenNode<SqlTok, SqlSyn>> second,
) => first
    .zip(second)
    .map<List<GreenNode<SqlTok, SqlSyn>>>(
      (pair) => <SqlGreen>[pair.$1, pair.$2],
    );

/// `parser` as its flat list of greens, or an empty list when it does not
/// match.
Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> optionalListPart(
  Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> parser,
) =>
    parser |
    succeed<ParseError, List<GreenNode<SqlTok, SqlSyn>>>(const <SqlGreen>[]);

/// One green as a single-element list, for [sqlNode] parts.
Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> greenList(SqlGreen green) =>
    succeed<ParseError, List<GreenNode<SqlTok, SqlSyn>>>(<SqlGreen>[green]);

/// A parser's green as a one-element list, for [sqlNode] parts.
Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> singlePart(
  Parser<ParseError, GreenNode<SqlTok, SqlSyn>> parser,
) => parser.map<List<GreenNode<SqlTok, SqlSyn>>>((g) => <SqlGreen>[g]);

/// `parser` as a one-element list, or an empty list when it does not match.
Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> optionalPart(
  Parser<ParseError, GreenNode<SqlTok, SqlSyn>> parser,
) =>
    singlePart(parser) |
    succeed<ParseError, List<GreenNode<SqlTok, SqlSyn>>>(const <SqlGreen>[]);
