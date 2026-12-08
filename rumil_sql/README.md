# rumil_sql

Spark SQL parsing built on [Rumil](https://pub.dev/packages/rumil): a lossless
green concrete syntax tree and a typed AST from one character-level parse.

**Status: experimental spike.** Version 0.0.1, `publish_to: none`. The subset is
one query with SELECT bodies, set operations, pipe operators, and transform
clauses; see `SPIKE.md` for the architecture measurements and `CONFORMANCE.md`
for the pinned Spark 4.2.1 parser-outcome baseline.

The parser accepts query statements, parameter markers (`?` and `:name`, with the gated `integerValue`/`singleStringLit` positions), quoted identifiers (backticked by default; double-quoted behind `double_quoted_identifiers`), relation clauses (`STREAM`, temporal `AS OF`, `CHANGES`, `WATERMARK`, `IDENTIFIED BY`, and `WITH` options), a DDL subset (`CREATE TABLE`, `REPLACE TABLE`, `CREATE VIEW`, `CREATE FUNCTION`, `CREATE SCHEMA`/`DATABASE`, `ALTER`, `DROP`), the `INSERT`, multi-insert, `DELETE`, `UPDATE`, and `MERGE` DML families, the `DESCRIBE`/`DESC` and `SHOW` metadata family, the `SET` family, the `DECLARE` variable family, the `USE` family, `EXPLAIN` over those statements, `TRUNCATE TABLE`, `RESET`, `REFRESH`, `CACHE`/`UNCACHE`/`CLEAR CACHE`, `MSCK REPAIR TABLE`, `REPAIR TABLE`, `EXECUTE IMMEDIATE`, and `ANALYZE TABLE`; other DDL is not supported.
`CONFORMANCE.md` reports the per-class acceptance parity against Spark's own
`sql-tests/results`, the false accepts and false rejects, and the grammar
coverage matrix. The parity target is 100% of the labelled default-configuration
corpus (16,530 statements). Eleven statements are excluded as config-variant:
`select 1 | extend y` at `pipe-operators.sql:292` and `table t | select x, y`
at `pipe-operators.sql:297` run with the single-character pipe disabled,
`predicate-functions.sql:89-93` run with
`spark.sql.legacy.bangEqualsNot=true`, and `view-schema-binding-config.sql:2-5`
run with `spark.sql.legacy.viewSchemaBindingMode=false`. Ten more are
measurement exclusions: nine `EXECUTE IMMEDIATE` blocks whose `ParseException`
was raised while executing the inner SQL, and the `identifier-clause.sql:1`
Hive template that Spark substitutes before parsing. The 2,280 scripting statements and the
41 config-variant inputs are documented gaps until they are labelled and
modelled.
The differential against SQLGlot and SQLFluff is a secondary cross-check.

## Two outputs, one parse

```dart
import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';

final result = parseSql('SELECT a, count(*) FROM t GROUP BY a');
switch (result) {
  case Success(:final value):
    value.green;   // GreenNode<SqlTok, SqlSyn>, lossless
    value.ast;     // SqlSelect, typed (null for DDL, DML, and metadata)
    value.ddl;     // SqlDdl for a DDL statement
    value.dml;     // SqlDml for an INSERT
    value.metadata; // SqlMetadata for DESCRIBE, SHOW, SET, DECLARE, USE,
                    // EXPLAIN, TRUNCATE, RESET, EXECUTE IMMEDIATE, and ANALYZE
    value.red;     // RedTree over the same green, with offsets
  case Partial(:final value):
    value.ast;     // null: the tree has recovery markers
  case Failure(:final errors):
    errors;        // no tree
}
```

`GreenNodeOps.toSource(value.green)` reproduces the input byte for byte,
comments and all. The AST is a second pass over the same tree
(`lib/src/lower.dart`), not a second grammar.

The parser flags are configuration, not SQL settings. `parseSql` takes them
directly; `SqlParserFlags` has value equality and the grammar cache is keyed by
dialect and flags:

```dart
final quoted = parseSql(
  'SELECT "x"',
  flags: const SqlParserFlags(doubleQuotedIdentifiers: true),
);
```

`parameter_substitution_enabled` defaults true, `double_quoted_identifiers`
false, and `legacy_identifier_clause_only` false.

## Supported subset

One statement per input, optional trailing `;`.

| Part | Forms |
|---|---|
| Statement | `queryBody [ORDER BY item, ...] [CLUSTER BY expr, ...] [DISTRIBUTE BY expr, ...] [SORT BY item, ...] [LIMIT (ALL \| expr)] [OFFSET expr]`; `WITH [RECURSIVE] name [(column, ...)] [MAX RECURSION LEVEL n] AS (query), ...` before the query |
| DDL | `CREATE [TEMPORARY \| TEMP] [EXTERNAL] TABLE [IF NOT EXISTS] name [(tableElement, ...)] [USING provider] (OPTIONS (key value, ... \| key = expression, ...) \| PARTITIONED BY (field, ...) \| SKEWED BY (name, ...) ON ((constant, ...) \| ((constant, ...), ...)) [STORED AS DIRECTORIES] \| CLUSTER BY (name, ...) \| CLUSTERED BY (name, ...) [SORTED BY (name [ASC \| DESC], ...)] INTO n BUCKETS \| ROW FORMAT ... \| STORED AS \| STORED BY ... \| COMMENT '...' \| DEFAULT COLLATION name \| LOCATION '...' \| TBLPROPERTIES (...))* [AS? query]`, where a table element is a column or a table constraint. A column is `name type [NOT NULL] [DEFAULT expression] [GENERATED ALWAYS AS (expression) \| GENERATED (ALWAYS \| BY DEFAULT) AS IDENTITY [(START WITH value \| INCREMENT BY value)*]] [COMMENT '...'] [(CONSTRAINT name)? (CHECK (expression) \| UNIQUE \| PRIMARY KEY \| REFERENCES name [(columns)]) [ENFORCED \| NOT ENFORCED \| RELY \| NORELY]*]*`; a table constraint is `(CONSTRAINT name)? (CHECK (expression) \| (UNIQUE \| PRIMARY KEY) (columns) \| FOREIGN KEY (columns) REFERENCES name [(columns)]) [characteristic]*`; `CREATE INDEX [IF NOT EXISTS] name ON [TABLE] name [USING type] (column [OPTIONS (...)], ...) [OPTIONS (...)]`; `CREATE TABLE [IF NOT EXISTS] name LIKE source [USING provider] [LOCATION '...'] [TBLPROPERTIES (...)]`; `CREATE [OR REPLACE] [(GLOBAL? TEMPORARY)] VIEW [IF NOT EXISTS] name [(name [COMMENT '...'], ...)] [COMMENT '...' \| WITH SCHEMA (BINDING \| COMPENSATION \| EVOLUTION \| TYPE EVOLUTION) \| DEFAULT COLLATION name \| TBLPROPERTIES (...)]* AS query` (`TEMP` is accepted; `GLOBAL` requires `TEMPORARY`); `CREATE [OR REPLACE] [GLOBAL] TEMPORARY VIEW name [(colTypeList)] USING provider [OPTIONS (...)]`; `CREATE [OR REPLACE] [TEMPORARY] FUNCTION [IF NOT EXISTS] name AS 'class' [(USING resource, ...)]`; `CREATE [OR REPLACE] [TEMPORARY] FUNCTION [IF NOT EXISTS] name (parameter type [NOT NULL] [DEFAULT expression] [COMMENT '...'], ...) [RETURNS (dataType \| TABLE [(colTypeList)])] [routine characteristics]* RETURN (query \| expression)`; `CREATE SCHEMA\|DATABASE [IF NOT EXISTS] name [COMMENT '...'] [LOCATION '...'] [DEFAULT COLLATION name] [WITH (DBPROPERTIES \| PROPERTIES) (...)]*`; `ALTER TABLE name RENAME TO newName`; `ALTER TABLE name RENAME COLUMN old TO new`; `ALTER TABLE name CHANGE [COLUMN] column TYPE type [COMMENT '...']`; `ALTER TABLE name ALTER COLUMN column (TYPE type \| COMMENT '...' \| FIRST \| AFTER name \| (SET \| DROP) [NOT] NULL \| SET DEFAULT expression \| DROP DEFAULT)`; `ALTER TABLE name ADD COLUMN\|COLUMNS (column type [NOT NULL] [DEFAULT expr] [COMMENT '...'] [FIRST \| AFTER name], ...)`; `ALTER TABLE name DROP COLUMN\|COLUMNS [IF EXISTS] (column, ...)`; `ALTER TABLE name SET\|UNSET TBLPROPERTIES [IF EXISTS] (...)`; `ALTER TABLE name [PARTITION (...)] SET LOCATION '...' \| SET SERDE '...' [WITH SERDEPROPERTIES (...)] \| SET SERDEPROPERTIES (...)`; `ALTER TABLE name ADD [IF NOT EXISTS] PARTITION (...) [LOCATION '...']`; `ALTER TABLE name PARTITION (...) RENAME TO PARTITION (...)`; `ALTER VIEW name AS? query \| WITH SCHEMA (BINDING \| COMPENSATION \| EVOLUTION \| TYPE EVOLUTION) \| SET\|UNSET TBLPROPERTIES [IF EXISTS] (...)`; `ALTER SCHEMA\|DATABASE name SET\|UNSET (DBPROPERTIES \| PROPERTIES) (...)`; `ALTER SCHEMA\|DATABASE name SET LOCATION '...' \| DEFAULT COLLATION name`; `DROP TABLE [IF EXISTS] name [PURGE]`; `DROP VIEW [IF EXISTS] name`; `DROP [TEMPORARY] FUNCTION [IF EXISTS] name`; `DROP SCHEMA \| DATABASE [IF EXISTS] name [CASCADE \| RESTRICT]`; `DROP TEMPORARY VARIABLE \| VAR [IF EXISTS] name`; `REPLACE TABLE name [(tableElement, ...)] [USING provider] (createTableClauses)* [AS? query]`, with the same free-order clauses as `CREATE TABLE`. `CREATE OR REPLACE TABLE` rejects. Other DDL forms reject |
| Metadata | `DESCRIBE \| DESC [TABLE] [EXTENDED \| FORMATTED] name [PARTITION (...)] [column] [AS JSON]`; `DESCRIBE \| DESC [QUERY] query`; `DESCRIBE \| DESC FUNCTION [EXTENDED] name` where the name is an identifier, string literal, or operator; `DESCRIBE \| DESC (SCHEMA \| DATABASE \| NAMESPACE) [EXTENDED] name`; `SHOW TABLES [IN \| FROM name] [LIKE? 'pattern']`; `SHOW TABLE EXTENDED [IN \| FROM name] LIKE 'pattern' [PARTITION (...)]`; `SHOW TBLPROPERTIES name [(key)]`; `SHOW COLUMNS (FROM \| IN) name [IN \| FROM name]`; `SHOW VIEWS [IN \| FROM name] [LIKE? 'pattern']`; `SHOW CREATE TABLE name [AS SERDE]`; `SHOW CURRENT (SCHEMA \| DATABASE \| NAMESPACE)`; `SHOW (NAMESPACES \| DATABASES \| SCHEMAS) [(FROM \| IN) name] [LIKE? 'pattern']`; `SHOW PARTITIONS name [PARTITION (...)]`; `SHOW [simpleIdentifier]? FUNCTIONS [(FROM \| IN) name] [LIKE? (name \| 'pattern')]`; `SHOW PROCEDURES [(FROM \| IN) name]`; `SHOW CATALOGS [LIKE? 'pattern']`; `SHOW COLLATIONS [LIKE? 'pattern']`; `DESCRIBE \| DESC PROCEDURE name`. `AS JSON` requires `EXTENDED` and no column name; a describe partition key without a value rejects |
| DECLARE | `DECLARE [OR REPLACE] [VARIABLE \| VAR] name [, name ...] [dataType] [(DEFAULT \| =) expression]`; a type or an initializer is required. `DECLARE name` and `DECLARE VARIABLE IF NOT EXISTS ...` reject; the cursor forms `DECLARE name [ASENSITIVE \| INSENSITIVE] CURSOR FOR query [FOR READ ONLY]`, `OPEN name [USING (...)]`, `FETCH [NEXT FROM \| FROM] name INTO name, ...`, and `CLOSE name` parse; the handler form rejects |
| USE | `USE [NAMESPACE \| DATABASE \| SCHEMA] name`, where the name is a multipart or identifier-lite name. A namespace word is read as a name when no name follows, so `USE schema` names a database. A double-quoted namespace name and a non-ANSI unquoted name reject; `USE CATALOG` is not in the pinned grammar |
| EXPLAIN | `EXPLAIN [LOGICAL \| FORMATTED \| EXTENDED \| CODEGEN \| COST] statement`, where the wrapped statement is any supported query, DDL, DML, metadata, SET, DECLARE, USE, TRUNCATE, RESET, EXECUTE IMMEDIATE, ANALYZE, or nested EXPLAIN statement |
| TRUNCATE | `TRUNCATE TABLE name [PARTITION (...)]`, where the name is a multipart or identifier-lite name. A missing `TABLE` or a missing name rejects |
| REPAIR | `[MSCK] REPAIR TABLE name [(ADD \| DROP \| SYNC) PARTITIONS]`, where the name is a multipart or identifier-lite name. The pinned rule has no `PARTITION (...)` spec, so `REPAIR TABLE t PARTITION (...)` rejects; `ALTER TABLE ... RECOVER PARTITIONS` is not implemented |
| EXECUTE IMMEDIATE | `EXECUTE IMMEDIATE expression [INTO name, ...] [USING (argument, ...) \| USING argument, ...]`, where the query string is any expression, the `INTO` targets are a comma-separated multipart-identifier list (`INTO (a, b)` rejects), and each `USING` argument is an expression with an optional alias. A repeated alias rejects at parse time; mixed named and positional arguments are accepted |
| RESET | `RESET [key]`, where the key matches Spark's `[A-Za-z0-9_.:]` configuration-key pattern. A bare `RESET` clears all configuration overrides; a key outside the pattern (`RESET bad-key`, `RESET a b`) rejects |
| REFRESH | `REFRESH TABLE name`, `REFRESH FUNCTION name`, or `REFRESH (stringLit \| .*?)`, where the name is a multipart or identifier-lite name and the resource is the remainder of the statement, stored trimmed and as written. `REFRESH TABLE` or `REFRESH FUNCTION` with no name is a resource, and a bare `REFRESH` is an empty resource, matching the pinned `.*?` |
| CACHE | `CACHE TABLE name [OPTIONS (key value, ...)] [(AS)? query]`; `UNCACHE TABLE [IF EXISTS] name`; `CLEAR CACHE`, where the name is a multipart or identifier-lite name. `CACHE LAZY TABLE` is outside this increment and rejects |
| ANALYZE | `ANALYZE TABLE name [PARTITION (...)] COMPUTE STATISTICS [NOSCAN \| FOR COLUMNS col, ... \| FOR ALL COLUMNS]`, where the name is a multipart or identifier-lite name. `ANALYZE TABLES` stays out; a word other than `NOSCAN` after `STATISTICS` rejects |
| COMMENT | `COMMENT ON (TABLE \| SCHEMA \| DATABASE \| NAMESPACE) name IS ('...' \| NULL)`, where the name is a multipart or identifier-lite name. `COMMENT ON VIEW` and `COMMENT ON COLUMN` are not in the pinned grammar and reject |
| SET | `SET`; `SET -v`; `SET key[=value]` with Spark's `[A-Za-z0-9_.:]` key pattern and an opaque value; `SET VARIABLE \| VAR name = expression, ...`; `SET VARIABLE \| VAR (name, ...) = (query)`; `SET PATH = (DEFAULT_PATH \| SYSTEM_PATH \| PATH \| CURRENT_DATABASE \| CURRENT_SCHEMA \| catalog.schema), ...`; `SET TIME ZONE ('zone' \| LOCAL \| INTERVAL ...)` where the interval must be a whole-second offset within ±18 hours with no day or month component; ``SET "configKey" [= `configValue`]``; `RESET "configKey"`. `SET -d`, an empty variable target, a one-part path schema, the out-of-range time-zone intervals, and `SET ROLE ...` reject |
| Extra statements | `SET CATALOG name`; `ANALYZE TABLES [(FROM \| IN) name] COMPUTE STATISTICS [simpleIdentifier]`; the `ALTER TABLE` remainder (`REPLACE COLUMNS (...)`, `DROP [IF EXISTS] PARTITION (...), ... [PURGE]`, `RECOVER PARTITIONS`, `CLUSTER BY (...)`/`CLUSTER BY NONE`, `DEFAULT COLLATION name`, `ADD tableConstraintDefinition`, `DROP CONSTRAINT [IF EXISTS] name [RESTRICT \| CASCADE]`); `CREATE VIEW ... AS codeLiteral`; `LOAD DATA [LOCAL] INPATH '...' [OVERWRITE] INTO TABLE name [PARTITION (...)]`; `ADD \| LIST simpleIdentifier ...`; `DROP INDEX [IF EXISTS] name ON [TABLE] name`; `CALL name (arguments)`; `CREATE MATERIALIZED VIEW name ...`, `CREATE STREAMING TABLE name ...`, and `CREATE FLOW name [COMMENT '...'] AS INSERT INTO ... query`. The 44 Hive native command heads (`CREATE ROLE`, `LOCK TABLE`, `SHOW ROLES`, `DFS`, and the rest) reject |
| INSERT | `[WITH [RECURSIVE] cte, ...] INSERT [WITH SCHEMA EVOLUTION] INTO\|OVERWRITE [TABLE] name [WITH (...)] [PARTITION (...)] [IF NOT EXISTS] [(BY NAME) \| (column, ...)] (VALUES ... \| query)`; `INSERT INTO name [alias] [WITH (...)] [BY NAME] REPLACE WHERE\|ON condition query`; `INSERT INTO name [alias] [WITH (...)] [BY NAME] REPLACE USING (column, ...) query`; `INSERT OVERWRITE [LOCAL] DIRECTORY 'path' [ROW FORMAT ...] [STORED AS (INPUTFORMAT '...' OUTPUTFORMAT '...' \| format) \| STORED BY 'handler' [WITH SERDEPROPERTIES (...)] ] query`; `INSERT OVERWRITE [LOCAL] DIRECTORY ['path'] USING provider [OPTIONS (...)] query` |
| Multi-insert | `[WITH [RECURSIVE] cte, ...] FROM relation (INSERT INTO [TABLE] name [PARTITION (...)] [IF NOT EXISTS] [(BY NAME) \| (column, ...)] (SELECT ... \| TRANSFORM ...))+`, with at least one branch. The FROM relation, the name, the partition spec, the column list, and the branch body are the existing rules. `INSERT OVERWRITE` inside a branch rejects |
| DELETE | `DELETE FROM name [alias] [WHERE expression]`, where the name is a multipart or identifier-lite name and the alias is the pinned `tableAlias`. A missing `FROM` or a missing name rejects |
| UPDATE | `UPDATE name [alias] SET col = expression, ... [WHERE expression]`, where the name is a multipart or identifier-lite name and the alias is the pinned `tableAlias`. A missing `SET` or a missing expression rejects |
| MERGE | `MERGE INTO target [AS alias] USING (name \| (query)) [AS alias] ON condition WHEN MATCHED [AND condition] THEN (DELETE \| UPDATE SET * \| UPDATE SET col = expression, ...) WHEN NOT MATCHED [AND condition] THEN (INSERT * \| INSERT (col, ...) VALUES (...)) WHEN NOT MATCHED BY SOURCE [AND condition] THEN (DELETE \| UPDATE SET col = expression, ...)`; the clauses keep the pinned order, all `WHEN MATCHED` before all `WHEN NOT MATCHED` before all `WHEN NOT MATCHED BY SOURCE`. `MERGE WITH SCHEMA EVOLUTION` and `WHEN NOT MATCHED BY TARGET` are out of this increment |
| Query body | `SELECT [/*+ hint, ... */] [ALL \| DISTINCT] item, ... [FROM relation] [WHERE expr] [GROUP BY item, ...] [HAVING expr] [WINDOW name AS spec, ...] [QUALIFY expr]`; `TABLE name`; `VALUES (...), ...`; `(query)`; `FROM relation [LATERAL VIEW ...] (SELECT ... [WHERE] [GROUP BY] [HAVING] [WINDOW] [QUALIFY] [ORDER BY] [CLUSTER BY] [DISTRIBUTE BY] [SORT BY] [LIMIT] [OFFSET] \| TRANSFORM/MAP/REDUCE ... [WHERE] [ORDER BY] [CLUSTER BY] [DISTRIBUTE BY] [SORT BY] [LIMIT] [OFFSET])*`; `body UNION \| INTERSECT \| EXCEPT \| MINUS [ALL \| DISTINCT] body`; `body \|> SELECT \| WHERE \| EXTEND \| SET \| DROP \| AS \| AGGREGATE \| JOIN \| PIVOT \| UNPIVOT \| TABLESAMPLE ... \| ORDER BY \| CLUSTER BY \| DISTRIBUTE BY \| SORT BY \| LIMIT ... [OFFSET ...] \| OFFSET ...` and the `\|` spelling; a leading `all` followed by a comma is the column `all`, not the quantifier |
| Transform | `SELECT TRANSFORM (expression, ...)`, `MAP expression, ...`, or `REDUCE expression, ...`, each with `[ROW FORMAT SERDE '...' [WITH SERDEPROPERTIES (...)] \| ROW FORMAT DELIMITED [FIELDS TERMINATED BY ... [ESCAPED BY ...]] [COLLECTION ITEMS TERMINATED BY ...] [MAP KEYS TERMINATED BY ...] [LINES TERMINATED BY ...] [NULL DEFINED AS ...]] [RECORDWRITER '...'] USING 'script' [AS (name, ...) \| AS (name type, ...) \| AS ((...))] [ROW FORMAT ...] [RECORDREADER '...']`, then the same optional `FROM`/`WHERE`/`GROUP BY`/`HAVING`/`WINDOW` clauses as a SELECT body. The `DISTINCT`/`ALL` quantifier, the SERDE format, and a non-newline `LINES TERMINATED BY` reject at parse time |
| Inline table | `VALUES (expr [AS name], ...), ... [AS? tableAlias [(column, ...)] \| AS (column, ...)]`; the table alias, the column list, and a `USING` column list accept `IDENTIFIER('...')` with the single-part rule; a row item may be an aliased expression, and the alias is dropped from the row value |
| Group by | `expr [[AS] alias]` (alias only in a pipe `AGGREGATE`); `ROLLUP(...)`, `CUBE(...)`, `GROUPING SETS (...)` with expressions, tuples, and `()`; `a, b WITH ROLLUP`, `a, b WITH CUBE`, and `a, b GROUPING SETS (...)`; nesting inside `GROUPING SETS`; `GROUPING`, `GROUPING_ID`, and `grouping__id` stay ordinary expressions |
| Select item | `*`, `qualifiedName.*`, either with `EXCEPT (name, ...)`, parenthesized `(*)`, `expr [[AS] alias]` where an alias may be `IDENTIFIER('...')`, and `expr AS (name, ...)`. Hints are `/*+ hintName [(primaryExpression, ...)] ... */` after `SELECT`; they are kept in the green tree and dropped from the AST, so `SELECT /*+ ... */ 1` has the `SELECT 1` AST. `/*+ */` rejects, and `IDENTIFIER(...)` inside a hint rejects |
| Relation | table (including a table named `values` when the next token can follow a relation), `(query)`, `(relation)` (including a parenthesized join whose first relation is an aliased subquery), `VALUES` inline table, or table function named by a qualified name or `IDENTIFIER(expr)`, with positional, `name => value`, or `TABLE(table) [PARTITION \| DISTRIBUTE BY ...] [ORDER \| SORT BY ...] [WITH SINGLE PARTITION]` arguments, including a named `name => TABLE(...)` table argument; `[NATURAL] [INNER \| CROSS \| LEFT \| RIGHT \| FULL \| SEMI \| ANTI] JOIN` with `ON` or `USING`, or `[INNER \| LEFT OUTER] JOIN ... (APPROX \| EXACT) NEAREST [k] BY (DISTANCE \| SIMILARITY) expr`; `PIVOT (...)` and `UNPIVOT [INCLUDE \| EXCLUDE NULLS] (...)` relation extensions; aliases with optional column lists; `TABLESAMPLE [(SYSTEM \| BERNOULLI)] (PERCENT \| ROWS \| BUCKET ... OUT OF ...) [REPEATABLE (seed)]` on a table, subquery, or parenthesised relation; comma-separated relation lists; `LATERAL` |
| Relation clauses | `STREAM name [CHANGES ...] [WITH (...)] [IDENTIFIED BY name] [WATERMARK namedExpression DELAY OF interval] [alias]`; `STREAM (name) ...`; `STREAM tableFunction`; `STREAM (tableFunction) ...`; `name [FOR] (SYSTEM_VERSION \| VERSION) AS OF version` or `name [FOR] (SYSTEM_TIME \| TIMESTAMP) AS OF value`; `name CHANGES FROM ... [TO ...]`; `WITH (...)`, `WATERMARK ... DELAY OF interval`, and `IDENTIFIED BY name` on the relation forms that take them. The continuation keeps `FROM stream JOIN t ON true` as the table join and `FROM STREAM JOIN t` as the stream of `JOIN` aliased `t`; `FROM stream SELECT/MAP/REDUCE ...` is the table stream with the FROM-first body |
| Lateral view | `LATERAL VIEW [OUTER] generator(arg, ...) tableAlias [AS column, ...]` after the FROM relations and before WHERE; the generator is a qualified function call, the table alias is required, and the column aliases are optional |
| Expression | literals, column references, function calls with one or more positional arguments (each optionally `*` or `qualifier.*`) or `name => value` arguments and `[WITHIN GROUP (ORDER BY ...)] [FILTER (WHERE ...)] [IGNORE \| RESPECT NULLS] [OVER windowSpec]`, lambdas (`x -> expr`, `(x, y, ...) -> expr`), row constructors (`(a, b, ...)`), subscripts (`base[index]`), field dereference (`base.field`, merged into the column name for a name base), semi-structured extraction (`base:path` with a JSON-like path), parentheses, scalar subqueries, `EXISTS (query)`, `[NOT] IN (query)`, unary and binary operators, `IS [NOT] NULL`, `IS [NOT] TRUE \| FALSE \| UNKNOWN`, `IS [NOT] DISTINCT FROM expr`, `[NOT] BETWEEN ... AND ...`, `[NOT] IN (...)` (including the `IN (*)` wildcard list), `[NOT] LIKE \| ILIKE` with an optional `ESCAPE` or `ANY \| SOME \| ALL (...)` quantifier, `[NOT] RLIKE`, the prefix `!`, `EXTRACT(field FROM source)`, an identifier-lite name as any part of a dotted name (`IDENTIFIER('s').tab`) or as a function name `IDENTIFIER(expr)(args)`, `TRIM([BOTH \| LEADING \| TRAILING] [trimStr] FROM src)`, `SUBSTRING \| SUBSTR(str FROM pos [FOR len])`, `OVERLAY(input PLACING replace FROM pos [FOR len])`, `POSITION(substr IN str)`, `STRUCT([expr [AS name] \| * \| qualifier.*], ...)`, `CASE [value] WHEN ... THEN ... [ELSE ...] END` (simple and searched), `CAST(expr AS type)`, `TRY_CAST(expr AS type)`, `expr::type`, `expr COLLATE name` (a multipart name), `CURRENT_DATE`, `CURRENT_TIMESTAMP`, `CURRENT_USER`, `USER`, `SESSION_USER`, `CURRENT_TIME`, `CURRENT_PATH`, `TIMESTAMPADD`/`DATEADD`/`DATE_ADD` and `TIMESTAMPDIFF`/`DATEDIFF`/`DATE_DIFF`/`TIMEDIFF` with a `datetimeUnit`, and `FIRST`/`ANY_VALUE`/`LAST` with an optional inner `IGNORE NULLS` |
| Parameters | `?` and `:name` as constants in expressions, predicates, `LIMIT`, and the other ungated expression positions; the gated forms in `CLUSTERED BY ... INTO ? BUCKETS`, `TABLESAMPLE (BUCKET ? OUT OF ?)`, `TABLESAMPLE (...) REPEATABLE (?)`, `VERSION AS OF ?/:name`, `WITH (k = ?)`, and `INTERVAL ? DAY`; mixed and adjacent strings in the constant, interval, and property positions. Typed literals take no marker (`DATE ?` rejects). Parser flags default to `parameter_substitution_enabled` true, `double_quoted_identifiers` false, `legacy_identifier_clause_only` false, and `legacy_setops_precedence_enabled` false; `parseSql(source, flags: ...)` is the public entry point |
| Identifiers | unquoted names; backticked names; double-quoted names only with `double_quoted_identifiers` true; `IDENTIFIER('...')` in the strict identifier positions (disabled by `legacy_identifier_clause_only`). Relation table, changelog, stream, DDL, DML, USE, and expression names use the pinned permissive identifier, so `a.join`, `left`, and `join` are valid parts; table aliases stay strict, so `AS join` and `AS left` reject |
| Window | a call suffix `IGNORE NULLS` or `RESPECT NULLS`; `OVER name`, `OVER (name)`, `OVER IDENTIFIER('name')`, or `OVER ([PARTITION \| DISTRIBUTE] BY expr, ... [ORDER \| SORT] BY sortItem, ... [ROWS \| RANGE bound [BETWEEN bound AND bound]])`; `CLUSTER BY` fills the partition list; `WINDOW name AS windowSpec, ...` in SELECT and pipe SELECT; the pipe SELECT right side accepts repeated `WINDOW` clauses |
| Literals | numbers (integer, decimal, exponent, and the suffixes `L`, `S`, `Y`, `F`, `D`, `BD`, with the lowercase floating forms `d` and `f`), strings (single-quoted, adjacent literals concatenated as in `stringLit : singleStringLit+`, `R'...'`), binary `X'...'`/`x'...'` literals decoded with Spark's odd-length rule, `NULL`, `TRUE`, `FALSE`, typed `DATE`/`TIME`/`TIMESTAMP`/`TIMESTAMP_NTZ`/`TIMESTAMP_LTZ` literals, including a named zone or a `UTC`/`GMT` numeric offset, `INTERVAL` values with units or a `TO` range, and the single-string form `INTERVAL '...'` |
| Types | `DATE`, `TIME[(p)] [WITHOUT TIME ZONE]`, `TIMESTAMP [WITH LOCAL TIME ZONE \| WITHOUT TIME ZONE]`, `TIMESTAMP_LTZ`, `TIMESTAMP_NTZ`, `INTERVAL [unit [TO unit]]`, `DECIMAL(p[, s])`, `STRING`/`CHAR`/`VARCHAR` with an optional `COLLATE name`, `ARRAY<t>`, `MAP<k, v>`, `STRUCT<>`/`STRUCT<name: t [NOT NULL \| ! NULL] [COMMENT '...'], ...>`, `GEOGRAPHY(ANY \| srid)`, `GEOMETRY(ANY \| srid)`, `VARIANT`, and other identifiers with optional numeric parameters. Bare `ARRAY`/`MAP`/`STRUCT` and nameless struct fields reject |
| Operators | `+ - * / % DIV \|\| << >> >>> & \| ^ = == != <> < <= > >= <=> AND OR NOT` |

Out of scope: pipe right sides that need
`WINDOW` or a CTE, and a pipe result clause combined with `LIMIT` or
`OFFSET` in the same pipe; DDL collation; DDL lambdas; `ARRAY`/`MAP`
constructors and `VARIANT` value semantics;
quantified comparison operators (`= ANY (...)`, `> ALL (...)`, which Spark
4.2.1 does not have); infix `!` under
`spark.sql.legacy.bangEqualsNot=true` (five corpus statements excluded from
the labelled denominator); interval arithmetic semantics; timezone
conversion; the rest of DDL, `INSERT OVERWRITE` inside a multi-insert,
`CREATE OR REPLACE TABLE`, `MERGE WITH SCHEMA EVOLUTION`, and
`WHEN NOT MATCHED BY TARGET`; the `ANALYZE` simple-identifier word other than
`NOSCAN`;
`COMMENT ON VIEW`, `COMMENT ON COLUMN`, and the `COMMENT ON` object kinds
outside the pinned grammar;
`USE CATALOG` (not in the pinned grammar) and the non-ANSI unquoted names
Spark's `exitUnquotedIdentifier` rejects;
the `DECLARE` handler form;
the `SET` forms outside the config, path, time-zone, quoted-config, and
variable alternatives;
`CACHE LAZY TABLE` and the other commands outside the metadata alternatives;
and Databricks commands. `GROUP BY ALL` is Databricks-only and is not in
Spark 4.2.1; it is not implemented.

## Tree shape

Every lexeme is one `SqlSyn.token` tree: the trivia that precedes it, then the
significant token as the last child. A token's span therefore includes its
leading whitespace and comments, and no syntax node has to carry trivia
children. The document ends with an EOF lexeme that holds the trailing trivia.
`SPIKE.md` records the other patterns that were considered and why this one
won.

Keywords are contextual. The lexer emits no keyword kind; a word is a keyword
only where the grammar consumes it as one, which Spark's `nonReserved` rule
requires (`SELECT from FROM t` is a projection of the column `from`).

## Resilience

Missing closers become zero-width `GreenMissing` placeholders (`expectToken`).
A select item or function argument that fails is skipped to the next clause
keyword or separator and kept as a `GreenUnexpected`. Anything left after the
statement is recovered the same way, so a `Partial` always round-trips.

```dart
final partial = parseSql('SELECT (a').valueOrNull!;
partial.errors.first.location;  // 1:10, expected ')'
```

## Development

```bash
printf 'dependency_overrides:\n  rumil:\n    path: ../rumil\n' > pubspec_overrides.yaml
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
```

`tool/measure.dart` reproduces the corpus timings and node counts in `SPIKE.md`.
`tool/fetch_reference.dart` fetches the pinned grammar, inputs, results, analyzer
results, and parser suites. `tool/l0.dart`, `tool/oracle.dart`, and
`tool/grammar_matrix.dart` reproduce the L0 table, the Spark-oracle parity
tables, and the grammar matrix in `CONFORMANCE.md`; `tool/differential.py`
reproduces the secondary SQLGlot/SQLFluff cross-check. `test/corpus/` holds 590
queries copied from Apache Spark's SQL test inputs; see
`test/corpus/README.md` for the file mapping.

## License

MIT.
