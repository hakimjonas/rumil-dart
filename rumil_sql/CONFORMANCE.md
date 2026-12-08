# Spark SQL conformance

This document records the conformance baseline for `rumil_sql` against Apache
Spark 4.2.1. The oracle is Spark's own recorded parser outcome: a query whose
result block is a `ParseException` was rejected by Spark's parser, and every
other block was accepted. SQLGlot and SQLFluff remain a secondary cross-check. Spark 4.3.0 is measured
separately in [SPARK_4_3_DELTA.md](SPARK_4_3_DELTA.md); that measurement changes
no parser behavior, and the 4.2.1 gate remains the contract.

The parser covers the query class, the documented DDL and DML subsets, and the
metadata and command families listed below. It does not parse the forms listed
under [Known gaps](#known-gaps). The per-class parity table and the grammar
matrix measure the distance to the full language; the 100% gate is the finish
line, not the current state.

A rejection in this document is an outer parse outcome: `parseSql` returns no
`Success` for the statement. A `ParseException` that Spark raises while
executing the inner SQL of `EXECUTE IMMEDIATE` is not an outer rejection; those
blocks are measurement exclusions, not labels.

The parity target is 100% of the labelled default-configuration corpus (16,530
statements). The labelled count was 16,551 before the 11 config-region
statements and the 10 measurement exclusions were removed. The 2,280 scripting
statements and the 41 config-variant inputs are documented gaps until they are
labelled and modelled.

## Pinned reference

| Item | Value |
|---|---|
| Repository | `apache/spark` |
| Tag | `v4.2.1` |
| Commit | `617618396087429b5627a86ce933bb0f5d6645cb` |
| Parser grammar | `SqlBaseParser.g4`, 79,742 bytes, SHA-256 `22f8da9555b632e8fa7ae8a1fb46f74be20f8e788e78d14d08097235952b06e2` |
| Lexer grammar | `SqlBaseLexer.g4`, 15,961 bytes, SHA-256 `08dd0747c33d2ec7d9e070a3e3404ea6e6d11c9160ed3e179df5f7abd9f19842` |
| Inputs | 350 `.sql` files, 2,385,621 bytes, tree SHA-256 `ac6e28830d4dea859331ff04df31efbdd31c191c5a633895f5f3ba710d5e6b53` |
| Results | 349 `.out` files, 5,704,195 bytes, tree SHA-256 `78a3d9d059fa412e02066c335a1c44af79f84b98baef1c65eea73fc10f7250ba` |
| Analyzer results | 344 `.out` files, 9,421,743 bytes, tree SHA-256 `37ff22b649e63cb27ca3a5f8a44cfa07c4187252e553f804d760d9e0d7bd88fd` |
| Parser suites | 15 `.scala` files, 523,649 bytes, tree SHA-256 `c0add0747ebd987fbd2ec44eebd7b5b1ecedcd8e48364cd6224c9cf2147c25c2` |

`tool/fetch_reference.dart` performs a blobless shallow clone of the tag,
sparse-checks out the grammar, inputs, results, analyzer results, and parser
suites, verifies the commit, and writes `.reference/manifest.json` with a
SHA-256 per artifact and a digest per tree. `.reference/` is gitignored; no
Spark artifact is vendored. The 7 `.java21` result variants in the results tree
are not fetched. The pinned tag has 349 `.out` result files, not the 208
recorded in the earlier baseline note. The lexer has 482 non-fragment rules plus
6 fragments (488 rules total), not 462.

The parser grammar has 285 rules and 1,552 alternatives when each rule is split
at its top-level `|`. The earlier 283/1,550 count came from a rule extractor
that missed `ansiNonReserved` and `nonReserved` when a comment separated the
rule name from its colon. The two keyword rules were already present as
alternatives inside `strictNonReserved`, so the corrected total is not
comparable with earlier coverage percentages: the rule count grew by two, and
`operatorPipeSetAssignmentSeq` now reports its own one alternative instead of
the 345 that belonged to `ansiNonReserved`.

## Method

1. `tool/l0.dart` walks the pinned inputs in sorted order and splits each file
   with `splitSqlStatements` from `lib/src/split.dart`. The splitter tracks
   single- and double-quoted strings, raw strings, backtick identifiers, dollar
   quoting, line comments, and block comments.
2. `tool/oracle.dart` parses every `-- !query` block in `results/*.out` into the
   query text, schema, and output. Output whose first non-empty line is
   `org.apache.spark.sql.catalyst.parser.ParseException` is a rejection; every
   other output is an acceptance (rows, a schema, an analyzed plan, or a later
   analysis error).
3. Blocks are aligned to the split statements per input file. Comments are
   stripped from both texts outside quoted strings and whitespace is collapsed.
   A direct positional match is used when the counts and texts agree; otherwise a
   longest-common-subsequence match preserves order and reports every unmatched
   item. No pair is guessed.
4. Every labelled statement is parsed with `parseSql`. `Success` is an
   acceptance; `Partial` and `Failure` are rejections, matching the L0 rule.
5. `tool/grammar_matrix.dart` enumerates the pinned parser and lexer rules and
   alternatives, attributes rules to statement classes by reachability from the
   `statement` alternatives, and records a status per rule.
6. `test/parser_suite_test.dart` runs the transcribed Spark parser-suite reject
   cases. Rejections pass; the recorded false accepts are pinned separately.

## Oracle coverage and alignment

| Measure | Count |
|---|---:|
| Result blocks | 19,296 |
| Blocks matched to statements | 16,551 |
| Config-region statements excluded | 11 |
| Measurement exclusions | 10 |
| Unmatched blocks | 2,745 |
| Unmatched statements | 2,285 |
| Labelled statements | 16,530 |
| Spark accepted | 16,271 |
| Spark rejected (`ParseException`) | 259 |

Unmatched blocks by reason: 2,618 `config-variant`, 125 `scripting-harness`, 2
`text-mismatch`. Unmatched statements by reason: 2,280 `scripting-harness`, 4
`text-mismatch`, 1 `ignored-input`.

- `config-variant`: 41 inputs contain only `--IMPORT`/`--SET` directives. Their
  results repeat another input under a different Spark configuration. They are
  not labelled because the same statement can have a different outcome under
  the variant; the default-configuration result is the oracle.
- `scripting-harness`: `scripting/randomly_generated_scripts.sql` is run by the
  SQL scripting suite, not `SQLQueryTestSuite`. Its 2,280 statements and 125
  blocks are a different runner and are excluded.
- `ignored-input`: `ignored.sql` is deliberately not run by the suite.
- `text-mismatch`: `comments.sql` and `postgreSQL/comments.sql` contain nested
  and unclosed block comments. Spark's parser and the splitter disagree on where
  the comment ends, so 4 statements and 2 blocks do not pair. The statements are
  reported, not forced.

Three statement-level configuration regions are excluded the same way. The
oracle tracks each toggle per file and excludes the statements that depend on a
non-default value: two statements after
`spark.sql.parser.singleCharacterPipeOperator.enabled=false`, the five infix-`!`
statements between `spark.sql.legacy.bangEqualsNot=true` and the restoring
`=false` in `predicate-functions.sql` (indices 89-93), and the four `WITH SCHEMA`
statements in `view-schema-binding-config.sql` (indices 2-5) after
`spark.sql.legacy.viewSchemaBindingMode=false`. The excluded statements are
recorded in `oracle.json` with their reason.

### Measurement exclusions

Ten matched statements are excluded from the labelled corpus before the
decision is computed. The exclusions change the labelled corpus, not the gate.
The statements remain in the 18,836-statement split and its SHA-256.

Nine blocks are labelled rejected only because Spark raised a
`ParseException` while parsing the inner SQL of `EXECUTE IMMEDIATE`. The
rejection names `"objectType" : "EXECUTE IMMEDIATE"`, so it is an
inner-execution outcome, not an outer parse rejection:

```text
execute-immediate.sql:53
-- internal syntax error
EXECUTE IMMEDIATE 'SELCT Fa'

execute-immediate.sql:54
-- internal syntax error - test that both parseQuery and parsePlan fail
EXECUTE IMMEDIATE 'SELCT Fa' INTO res_id

execute-immediate.sql:74
EXECUTE IMMEDIATE sql_string

identifier-clause.sql:199
-- Test 11: Complex - IDENTIFIER with nested string operations
EXECUTE IMMEDIATE 'SELECT IDENTIFIER(concat(:schema, ''.'', :table, ''.c1'')) FROM VALUES(named_struct(''c1'', 100)) AS IDENTIFIER(:alias)(IDENTIFIER(:schema ''.'' :table))'
  USING 'identifier_clause_test_schema' AS schema, 'my_table' AS table, 't' AS alias

identifier-clause.sql:210
-- Test 20: Error case - IDENTIFIER with too many parts from parameter coalescing
-- This should error as column alias must be single identifier
EXECUTE IMMEDIATE 'SELECT 1 AS IDENTIFIER(:schema ''.'' :col)'
  USING 'identifier_clause_test_schema' AS schema, 'col1' AS col

parse-query-correctness.sql:57
-- Garbage queries

EXECUTE IMMEDIATE 'SELECT 1 JOIN SELECT 2' INTO v1

parse-query-correctness.sql:59
EXECUTE IMMEDIATE 'SELECT 1 VALUES (1)' INTO v1

parse-query-correctness.sql:61
EXECUTE IMMEDIATE 'SELECT 1 alias garbage garbage garbage' INTO v1

parse-query-correctness.sql:63
EXECUTE IMMEDIATE 'SELECT 1 WITH abc' INTO v1
```

One statement is a pre-substitution Hive template. Spark substitutes
`${colname}` before parsing; the parser sees the raw template:

```text
identifier-clause.sql:1
SELECT IDENTIFIER(${colname} || '_1') FROM VALUES(1) AS T(c_1)
```

`oracle.json` records all ten under `alignment.labelExclusions`, with each
statement's file, index, class, reason (`inner-execution` or `hive-template`),
and text. The config-region exclusions stay separate under
`alignment.configVariants`. The labelled denominator is 16,530: 16,551 matched
blocks minus the 11 config-region statements and these 10 statements.

The analyzer results are a cross-check for accepted query statements. Blocks
were paired by normalized text, not by index. 19,171 analyzer blocks compared
with the results: 19,171 agree, 0 disagree. The analyzed plan exists for every
block that the results label accepted.

## Per-class parity

Parity is `(trueAccept + trueReject) / labelled`, not the acceptance rate. A
false accept is a statement Spark's parser rejects and `parseSql` accepts; a
false reject is the reverse.

| Class | Labelled | Spark accepted | Spark rejected | True accept | True reject | False accept | False reject | Parity |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| select | 12367 | 12155 | 212 | 12155 | 212 | 0 | 0 | 100.00% |
| with | 272 | 268 | 4 | 268 | 4 | 0 | 0 | 100.00% |
| ddl | 2075 | 2055 | 20 | 2055 | 20 | 0 | 0 | 100.00% |
| dml | 869 | 869 | 0 | 869 | 0 | 0 | 0 | 100.00% |
| set | 281 | 273 | 8 | 273 | 8 | 0 | 0 | 100.00% |
| describe | 173 | 166 | 7 | 166 | 7 | 0 | 0 | 100.00% |
| other | 493 | 485 | 8 | 485 | 8 | 0 | 0 | 100.00% |
| total | 16530 | 16271 | 259 | 16271 | 259 | 0 | 0 | 100.00% |

SELECT acceptance is 12,155 of 12,367 (98.3%) and parity is 100.00%. The query
class (SELECT and WITH) is 12,423 true accepts and 216 true rejects of 12,639,
a parity of 100.00%; WITH contributes 4 true rejects and no false rejects. The
DDL class accepts 2,055 of its 2,075 labelled statements and rejects all 20
Spark rejects, a parity of 100.00%. The DML class accepts all 869 of its
labelled statements, a parity of 100.00%; the insert, `DELETE`, `UPDATE`, and
`MERGE` forms all parse. The describe class accepts all 166 of its labelled
accepts and rejects all 7, a parity of 100.00%; that class is complete. The
other class accepts all 485 labelled accepts and rejects all 8 Spark rejects,
a parity of 100.00%; the 106 `EXECUTE IMMEDIATE` statements are now in that
group. The set class accepts all 273 labelled accepts and keeps all 8 Spark
rejects, a parity of 100.00%. The overall parity is 100.00%; every labelled
statement now matches Spark's outer parse outcome. The labelled corpus is 16,530
after excluding the 11 config-region statements and the 10 measurement
exclusions.

The class fix moves `TABLE`, `VALUES`, and parenthesized query statements from
`other` to `select`. It moves 241 statements, not only the 20 true accepts: 20
true accepts, 190 false rejects, and 31 true rejects. The query denominator
therefore changes from 12,406 to 12,647. The select denominator changes from
12,134 to 12,375. The two class tables are not comparable with the previous
increment without this correction.

## Validation false accepts (fixed)

The previous baseline accepted 99 statements that Spark's parser rejects. This
increment makes all 99 non-`Success`; the SELECT false-accept count is 0 and the
true accepts are unchanged at 9,598. The checks run at parse time and report a
located error at the offending value.

| Category | Count | Rule |
|---|---:|---|
| Typed date/time/timestamp | 43 | `SparkDateTimeUtils.stringToDate`, `stringToTime`, and `parseTimestampString`; special values `epoch`/`now`/`today`/`tomorrow`/`yesterday`; `dateadd`-family string units rejected |
| Interval literals | 36 | Year-month and day-time families do not mix; `TO` pairs are `YEAR TO MONTH` and the day-time pairs; the value format and component ranges match `IntervalUtils` |
| Numeric range and suffix | 6 | `Y`/`S`/`L` ranges, `F`/`D` finite and float range, `BD` precision and scale at most 38 |
| `IDENTIFIER(...)` and hints | 5 | Empty or whitespace-bearing identifier literals; multi-column subqueries; `IDENTIFIER` inside a `/*+ ... */` hint |
| Inline-table arity | 4 | Every row has the first row's width and the alias list matches it |
| Cast and type validation | 2 | Unknown type names, and `CHAR`/`CHARACTER`/`VARCHAR` without a length |
| `LATERAL` join constraint | 2 | `NATURAL JOIN LATERAL` and `JOIN LATERAL ... USING` |
| Unclosed block comment | 1 | Nested block comments; an unclosed outer comment fails at its opener |

Fixed samples and their valid counterparts:

| Invalid | Valid counterpart |
|---|---|
| `date '2016-33-11'` | `date '2016-03-11'` |
| `time '24:00:00'` | `time '23:59:59'` |
| `timestamp '2016-33-11 20:54:00.000'` | `timestamp '2016-03-11 20:54:00.000'` |
| `interval 4 month 2 weeks 3 microseconds` | `interval 4 months 2 years` |
| `interval '20 15:40:32.99899999' day to hour` | `interval '20 15:40:32.99899999' day to second` |
| `select 128Y` | `select 127Y` |
| `select 9223372036854775808L` | `select 9223372036854775807L` |
| `select 1.20E-38BD` | `select 1.20E-28BD` |
| `select * from values ("one", 2.0), ("two") as data(a, b)` | `select * from values ("one", 2.0), ("two", 3.0) as data(a, b)` |
| `select cast('a' as CHAR)` | `select cast('a' as VARCHAR(10))` |
| `select cast(1 as badtype)` | `select cast(1 as DECIMAL(10,2))` |
| `select * from t1 NATURAL JOIN LATERAL (SELECT 1)` | `select * from t1 CROSS JOIN LATERAL (SELECT 1)` |
| `select * from t1 JOIN LATERAL (SELECT 1) USING (c2)` | `select * from t1 JOIN LATERAL (SELECT 1) ON c2 = 1` |
| `select IDENTIFIER('c 1')` | ``select IDENTIFIER('`c 1`')`` |
| the unclosed comment in `comments.sql` | a closed block comment |

The timestamp literal accepts the `UTC` and `GMT` numeric offsets
(`UTC+080000`, `GMT+08:00:00`) in addition to the named zones and the bare
offsets. The offset is validated as the equivalent bare offset, and the
original text stays in the AST.

The pinned oracle rejects the mixed-unit literal `interval 3 month 1 hour`
(`_LEGACY_ERROR_TEMP_0029` when used in `CAST(interval 3 month 1 hour AS
string)`). The parser rejects it as a mixed-family interval. The same-family
multi-unit form `interval 3 year 1 month` remains accepted.

The 99 were validation gaps inside the implemented subset. The parser does not
gain a statement form in this increment.

## Set operations

The query grammar now covers `UNION`, `INTERSECT`, `EXCEPT`, and the `MINUS`
spelling of `SETMINUS`, with `ALL`/`DISTINCT` and the default precedence:
`INTERSECT` binds tighter than `UNION`/`EXCEPT`, and the lower level is
left-associative. Parentheses group an operand and keep its own query-level
organization. The legacy `legacy_setops_precedence_enabled` configuration is
selected by `SqlParserFlags.legacySetopsPrecedenceEnabled`; it puts every set
operator on one left-associative level.

Query primaries are the SELECT specification, `TABLE name`, the inline table
(`VALUES ...`), and `( query )`. `fromStatement`, `CLUSTER BY`, `DISTRIBUTE BY`,
`SORT BY`, and the window clause stay out. `ORDER BY`, `LIMIT (ALL |
expression)`, and `OFFSET expression` are query-level, in that order.

The AST now has a query body plus organization:

- `SqlQuery` holds `body`, `orderBy`, `limit`, `offset`, and `dialect`.
- `SqlQueryBody` is sealed: `SqlSelect`, `SqlSetOperation`, `SqlTableQuery`,
  `SqlInlineTableQuery`, and `SqlParenthesizedQuery`.
- `SqlSetOperation` holds `kind` (`union`, `intersect`, `except`), `all`,
  `left`, and `right`. `left` and `right` are bodies; a parenthesized operand is
  a `SqlParenthesizedQuery` holding a `SqlQuery`, so precedence and nested
  organization are carried by the tree.
- `SqlSelect` is now a body: quantifier, items, from, where, groupBy, having.
  The order, limit, and offset moved to `SqlQuery`.

`SqlOffset(expression)` is a separate node from the `SqlLimit` hierarchy; an
offset skips rows without bounding the result. `LIMIT ALL OFFSET n`,
`LIMIT n OFFSET m`, `ORDER BY ... OFFSET n`, and `OFFSET n` alone parse.
`OFFSET` before `LIMIT` or `ORDER BY` rejects. The offset expression is the
full expression level, so `OFFSET (CASE WHEN ... END)` parses. The same
organization parser serves top-level queries, parenthesized queries, and
subqueries, so `EXISTS (SELECT ... OFFSET n)` and scalar subqueries inherit it.

The API break is deliberate: `SqlParsed.ast` is `SqlQuery?`; `SqlSubquery`,
`SqlExists`, `SqlInSubquery`, and `SqlScalarSubquery` hold `SqlQuery`;
`lowerDocument` returns `SqlQuery?`; `lowerStatement` is replaced by
`lowerQuery`. Every consumer, test, and the measurement tool were updated.

Set-operation delta: the `set operation` cause fell from 404 to 10. The 10 are
pipe operators (`table t |> ...`), not set operations. The 19 star `EXCEPT`
cases were fixed in increment 6. Another 269 false rejects contain a
set-operation keyword because the statement also needs a CTE, a pipe operator,
or another missing feature; those are secondary gaps, listed below.

Nested block comments now follow Spark's nesting rule. A closed nested comment
is one trivia token and parses; an unclosed outer comment fails at its opener
with a located error. `comments.sql` moved from 5 false rejects to 0: the five
accepted nested-comment statements now parse, and the two unclosed statements
remain rejections.

`WITH ... INSERT`/`UPDATE`/`DELETE`/`MERGE` is classified DML by the splitter;
`WITH ... SELECT` stays `with`. The four moved statements explain the class
delta: `with` 276 to 272, `dml` 865 to 869.

## Collation and star EXCEPT

The expression grammar now has the `COLLATE` postfix at the primary level:
`primaryExpression COLLATE multipartIdentifier`. It binds to one operand, so
`a + b COLLATE utf8_lcase` is `a + (b COLLATE utf8_lcase)` and
`(a + b) COLLATE utf8_lcase` is the parenthesized expression. The postfix also
applies after a cast: `CAST(x AS STRING) COLLATE utf8_lcase` is an expression
collation, distinct from `CAST(x AS STRING COLLATE utf8_lcase)`, which is a type
collation.

`STRING`, `CHAR`/`CHARACTER`, and `VARCHAR` accept a trailing `COLLATE` name in
the type grammar. `CAST(x AS STRING COLLATE utf8_lcase)`,
`CAST(x AS VARCHAR(10) COLLATE sr_ci_ai)`, and
`CAST(x AS CHAR(10) COLLATE utf8_binary)` parse. `CHAR` without a length remains
a Spark parse rejection (`charVarcharTypeMissingLengthError`); the charter's
`CAST(x AS CHAR COLLATE utf8_binary)` sample is therefore rejected, and
`CHAR(10)` is the valid form. The collation name is not validated at parse time.

The star grammar now accepts `EXCEPT (name, ...)` on `*` and `qualifier.*`:
`SELECT * EXCEPT (a)`, `SELECT * EXCEPT (a, b)`, and `SELECT t.* EXCEPT (a)`.
The dispatch after `EXCEPT` tries the parenthesized column list first and
backtracks when it is not a list. `SELECT a EXCEPT SELECT b` remains the set
operation, and `SELECT * EXCEPT (a) EXCEPT SELECT 1` is a set operation whose
left star has an exclusion.

AST additions: `SqlCollate(operand, collation)`, `SqlType.collation`, and
`SqlStar.excluded`. `SqlStarItem` carries the same `excluded` list for the
select-list form.

Deltas: the `COLLATE` cause fell from 194 to 0; the star-`EXCEPT` cause fell
from 19 to 0. The class move is larger than the 20 true accepts because 190
false rejects and 31 true rejects also move into `select`; the query
denominator is 12,647. The remaining 10 `set operation` causes are pipe
operators (`table t |> ...`), not set operations. The newly classified `table`
pipe statements put `symbol |` at the top of the select cause table with 140
statements.

## Pipe operators

`queryTerm` is a single left fold over three tail kinds: `INTERSECT` (tightest,
right operand `_intersectTerm`), `UNION`/`EXCEPT`/`MINUS` (right operand
`_intersectTerm`), and the pipe (loosest, right operand fixed). The shapes are
tested:

- `A UNION B |> SELECT x` is a pipe of the union.
- `A |> SELECT x UNION B` is a union of the pipe.
- `A INTERSECT B |> SELECT x` is a pipe of the intersect.
- `A |> SELECT x |> WHERE y` is a left-associated pipe chain.
- `TABLE t |> SELECT x ORDER BY y` is a query with a pipe body and query-level
  order.
- `TABLE t |> ORDER BY x` is a `SqlPipeOrderBy`; `|> ORDER BY x |> LIMIT 1` is
  two pipe nodes.
- `TABLE t |> LIMIT 1 ORDER BY x` is a pipe limit plus query-level order.
- `TABLE t |> LIMIT 2 OFFSET 1` is a `SqlPipeLimit` carrying the offset;
  `|> OFFSET 1` is a `SqlPipeOffset`.
- `TABLE t |> ORDER BY x LIMIT 1` and `TABLE t |> ORDER BY x OFFSET 1` are
  rejections: the pipe organization parses both clauses and rejects the second.

Right sides reuse existing clauses: `SELECT [DISTINCT | ALL] items [GROUP BY
items]` (no FROM, HAVING, or WINDOW), `WHERE`, `EXTEND namedExpressionSeq`,
`SET name = expr, ...` (single-part keys), `DROP name, ...`, `AS identifier`
(including `AS IDENTIFIER('literal')`), `AGGREGATE items [GROUP BY
namedExpression, ...]`, exactly one `joinRelation`, a set operation with a
`queryPrimary`, and `ORDER BY`, `LIMIT`, `LIMIT ... OFFSET ...`, or `OFFSET`
(one result clause per pipe). The right side can also
use `TABLE`, `VALUES`, and parenthesized query sources. `PIVOT` and `UNPIVOT`
right sides were added in increment 14. `FROM`, CTEs, `TABLESAMPLE`, `WINDOW`,
and `CLUSTER`/`DISTRIBUTE`/`SORT BY` are out; a pipe rejects ORDER BY combined
with LIMIT or OFFSET. A pipe `SELECT` uses
the same group-by parser as a plain `SELECT`, so `ROLLUP`, `CUBE`,
`GROUPING SETS`, and the suffix forms lower to the analytics nodes; a pipe
`AGGREGATE` rejects every one of them.

AST: `SqlPipe(input, operator)` is a `SqlQueryBody`. `SqlPipeOperator` is
sealed over `SqlPipeSelect`, `SqlPipeWhere`, `SqlPipeExtend`, `SqlPipeSet`,
`SqlPipeDrop`, `SqlPipeAlias`, `SqlPipeJoin`, `SqlPipeAggregate`,
`SqlPipeOrderBy`, `SqlPipeLimit`, and `SqlPipeOffset`. `SqlPipeLimit` carries
an optional `SqlOffset`; `SqlPipeOffset` is the offset-only form.
`SqlAssignment(name, expression)` is a
`SET` assignment; a pipe aggregate's `GROUP BY` is a `List<SqlGrouping>` whose
plain items are `SqlGroupingExpression(expression, alias)`. A pipe set
operation lowers to the existing
`SqlSetOperation(kind, input, right, all)`; the green tree keeps the `|>` token
so the source round-trips. A pipe select is not a `SqlSelect`.

The `|` spelling is accepted when the next significant word is Spark's
`operatorPipeStartWords`; `||` remains concat and `|` before a non-pipe word is
bitwise OR. `SELECT 3 | 4 AS result` stays a bitwise OR; `SELECT a | extend y`
is a pipe. The expression `|` operator checks the same predicate and fails so
the query-level pipe can consume the token.

Parse-time rejections: empty right side, multi-part or aliased `SET`, an `AS`
right side that is not one identifier or one `IDENTIFIER` part, `EXTEND
DISTINCT`, empty `AGGREGATE`, every grouping-analytics form in an aggregate
(`ROLLUP`, `CUBE`, `GROUPING SETS`, and the `WITH`/suffix forms), `GROUP BY
ALL`, `GROUPING`/`GROUPING_ID` in an aggregate, a window spec in an aggregate,
a grouping alias in a pipe `SELECT`, two result clauses (`ORDER BY` combined
with `LIMIT` or `OFFSET`), more than one join,
and `FROM` as a right side. `TABLE other |> AGGREGATE` with neither a list nor
a grouping is a Spark `ParseException` (`_LEGACY_ERROR_TEMP_0035`), so the
parser rejection is a true reject, not a deliberate false reject.
`TABLE other |> AGGREGATE GROUP BY` is accepted by Spark as a grouping on the
column `group` with alias `by`; the bare-alias stop set still rejects it, so it
stays a false reject.

Config region: `pipe-operators.sql` toggles
`spark.sql.parser.singleCharacterPipeOperator.enabled` around two statements.
The oracle tracks the toggle per file and excludes statements in the off
region that contain a single-character pipe: index 292
(`select 1 | extend y`) and index 297 (`table t | select x, y`). These two
exclusions took the labelled denominator from 16,551 to 16,549; increment 15
removes five more `bangEqualsNot` statements and the current denominator is
16,540 after the increment-49 view-schema exclusions. The excluded statements are recorded in `oracle.json` with their
reason.

Delta: the pipe cause fell from 140 to 0. Overall true accepts moved from
10,348 to 10,526 and overall false rejects from 5,930 to 5,751. The 274
labelled pipe statements (2 excluded) are 181 true accepts, 57 false rejects,
34 true rejects, and 0 false accepts. At increment 13 the 57 false rejects
decomposed as `fromStatement`/CTE 15, window clause 15, `TABLESAMPLE` 8,
`OFFSET`/`CLUSTER`/`DISTRIBUTE`/`SORT` 8, `PIVOT` 6, `UNPIVOT` 3, and
aggregate-expression gaps 2.

Increment 19 added the pipe organization's `OFFSET`. `|> limit 2 offset 1`,
`|> limit all offset 0`, and `|> offset 1` parse and keep the offset in the
AST. The 14 remaining pipe false rejects are `TABLESAMPLE` 8,
`CLUSTER`/`DISTRIBUTE`/`SORT` 4, a pipe `WINDOW` 1, and `AGGREGATE GROUP BY`
1.

## Grouping analytics

One group-by parser now serves the `SELECT` body, the pipe `SELECT`, and the
pipe `AGGREGATE`. It matches Spark's `aggregationClause`:

- A comma-separated list of `groupingAnalytics` or named expressions. The
  analytics branch is tried first, so `CUBE(a)` in a group-by position is a
  cube node, not a function call. `GROUPING(a)` remains a function call because
  `GROUPING SETS` is recognized only as the two words followed by `(`.
- `ROLLUP(...)` and `CUBE(...)` hold grouping sets. A grouping set is
  `(expr, ...)`, the empty set `()`, or a bare expression normalized to a
  one-element set.
- `GROUPING SETS (...)` holds grouping elements. An element is a grouping set
  or nested analytics; the nesting is kept in the AST rather than flattened.
- An all-plain list may end with `WITH ROLLUP`, `WITH CUBE`, or `GROUPING SETS
  (...)`. The `WITH` forms normalize to `SqlRollup`/`SqlCube` with one set per
  expression. A suffix `GROUPING SETS` keeps the preceding expressions in
  `SqlGroupingSets.plain`, separate from its sets.
- Ordinals are ordinary numeric literals; no resolution happens at parse time.

The AST replaces the three `List<SqlExpression>` group-by fields and removes
`SqlNamed`:

- `SqlGrouping` is sealed over `SqlGroupingExpression(expression, alias)`,
  `SqlGroupingSetNode(expressions)`, `SqlRollup(sets)`, `SqlCube(sets)`, and
  `SqlGroupingSets(elements, plain)`.
- `SqlSelect.groupBy`, `SqlPipeSelect.groupBy`, and
  `SqlPipeAggregate.groupBy` are `List<SqlGrouping>`. This is an API break:
  `SqlNamed` is gone and the three fields are retyped; every consumer and the
  measurement tool were updated.

Validations, each a located parse rejection:

| Rule | Spark source | Example |
|---|---|---|
| `ROLLUP`/`CUBE` do not accept an empty member, including a nested one | `AstBuilder.visitGroupingAnalytics`, `invalidGroupingSetError` | `GROUP BY ROLLUP(())`, `GROUPING SETS (ROLLUP(()))` |
| No suffix after an analytics item | `aggregationClause` has no such alternative | `GROUP BY a, CUBE(b) WITH ROLLUP` |
| A grouping alias is rejected where `allowNamedGroupingExpressions = false` | `AstBuilder.withAggregationClause` | `SELECT ... GROUP BY a AS x`; legal in a pipe `AGGREGATE` |
| Every analytics form is rejected in a pipe `AGGREGATE` | `visitOperatorPipeAggregate` | `ROLLUP`, `CUBE`, `GROUPING SETS`, `WITH ROLLUP`, nested forms |
| `GROUPING SETS` needs at least one element | `groupingAnalytics` requires `groupingElement`/`groupingSet` | `GROUPING SETS ()`; accepted: `GROUPING SETS (())` |

`GROUPING SETS (())` is accepted: its element is an empty grouping set, not an
empty `ROLLUP`/`CUBE` member. `GROUP BY ()` and `GROUP BY WITH ROLLUP` fail
naturally because the item list is empty.

Delta: grouping sets, the largest SELECT cause at 132, moved 152 statements
from false reject to true accept. SELECT true accepts moved from 10,526 to
10,678, and SELECT false rejects from 1,635 to 1,483. The remaining three
grouping statements are blocked by other features: `IS DISTINCT FROM`,
`FILTER`, and the simple `CASE` form. All 14 Spark parse rejections that
contain a grouping keyword stay rejected, including the repeated
`ROLLUP(())`/`CUBE(())` and empty `WITH` forms.

## Binary literals

`X'...'` and `x'...'` are type constructors in every atom position. The
grammar mirrors Spark's `literalType BINARY_HEX` and `constant` type
constructor: `X` followed by exactly one `singleStringLitWithoutMarker`, a
single- or double-quoted string with no concatenation and no parameter marker.
`X '00'`, `X "00"`, and `x'00'` parse; `X` alone stays the column `X`; any
other identifier followed by a string (`foo 'bar'`) stays a parse rejection.

The content is checked after string-escape decoding. Every character must be a
hex digit; empty content is valid and decodes to zero bytes. Odd length follows
Spark's `Hex.unhex`: the first character is the low nibble of the first byte,
then the remainder is read in pairs.

| Literal | Bytes |
|---|---|
| `X''` | `[]` |
| `X'00'` | `[0x00]` |
| `X'1'` | `[0x01]` |
| `X'A'` | `[0x0A]` |
| `X'ABC'` | `[0x0A, 0xBC]` |
| `X'001F'` | `[0x00, 0x1F]` |
| `X'4561736F6E'` | `[0x45, 0x61, 0x73, 0x6F, 0x6E]` |

Invalid hex (`X'XuZ'`, `X'0g'`, `X' 00'`) is a located parse rejection,
matching Spark's `cannotParseValueTypeError("X", value, ctx)`. The AST node is
`SqlBinaryLiteral(bytes, raw)`, distinct from `SqlTypedLiteral`; the raw source
stays on the node and in the green tree.

Delta: the `hex/binary` SELECT cause fell from 123 to 1. The X-literal false
rejects fell from 125 to 8; the 8 remaining are blocked by `WITHIN GROUP` (3)
and geospatial type casts (5), not by literal parsing. The one statement still
labelled `hex/binary` is `listagg.sql:38`, which also uses `WITHIN GROUP`.

## Function-call suffixes and sort ordering

A function call now parses its suffixes in Spark's fixed order:

```text
name '(' (DISTINCT? expression (',' expression)*)? ')'
  (WITHIN GROUP '(' ORDER BY sortItem (',' sortItem)* ')')?
  (FILTER '(' WHERE booleanExpression ')')?
  (OVER windowSpec)?
```

`WITHIN GROUP` requires `ORDER BY` and at least one sort item. `FILTER`
requires `( WHERE condition )`. The order is fixed: `FILTER` before `WITHIN
GROUP` rejects, and neither suffix may repeat. Both compose with `OVER` in the
order written.

AST: `SqlFunctionCall` gains `List<SqlSortKey>? withinGroup` and
`SqlExpression? filter`, both null when absent. `SqlSortKey` gains
`SqlNullsOrdering? nulls` (`first`/`last`), defaulting to null. The shared
`sortItem` rule now accepts `[NULLS FIRST | LAST]` after the optional
direction, so the query-level `ORDER BY`, the window `ORDER BY`, and the
`WITHIN GROUP` order list all carry it.

`FILTER` and `WITHIN` are non-reserved. `filter(x)`, `within(x)`, `a.filter`,
`a.within`, `SELECT count(x) filter`, and `SELECT count(x) within` keep their
old meanings. A suffix is recognized only when the keyword starts the required
parenthesised clause. The `IDENTIFIER(...)` identifier-lite check applies only
when the call has one argument, no `DISTINCT`, no `FILTER`, and no `OVER`; a
`WITHIN GROUP` order does not exempt it.

Parse-time rejections, each located: empty or missing `WITHIN GROUP` order list,
missing `ORDER BY`, missing `(`, empty or missing `FILTER` condition, missing
`WHERE`, a non-parenthesised suffix where no alias is allowed, `FILTER` before
`WITHIN GROUP`, and repeated suffixes. `(IGNORE | RESPECT) NULLS` and
`setQuantifier ALL` remain out of scope.

Delta: the `FILTER` cause fell from 86 to 0 as a first cause, and `WITHIN
GROUP` fell from 100 to 6. The sort-item change reduced `nulls ordering` from
48 to 9. SELECT true accepts moved from 10,797 to 11,009 and SELECT false
rejects from 1,364 to 1,152. The remaining SELECT-class `WITHIN GROUP`
statements need a window frame or a named `WINDOW` clause; the `WITH ... SELECT`
listagg statements are class `with` and CTE-blocked. The remaining SELECT-class
`nulls ordering` statements are the `IGNORE NULLS` window forms. The
SELECT-class `FILTER` residue is mostly lambdas, window frames, and the
`TRANSFORM ... USING` form.

## Windows

`windowSpec` now has all three alternatives: a bare name, `( name )`, and the
parenthesised definition with optional `PARTITION`/`DISTRIBUTE`, `ORDER`/`SORT`,
`CLUSTER BY`, and a `ROWS`/`RANGE` frame. The frame accepts one bound or
`BETWEEN` two bounds. `UNBOUNDED PRECEDING`, `UNBOUNDED FOLLOWING`, `CURRENT
ROW`, and literal `expr PRECEDING`/`FOLLOWING` bounds all parse; the green tree
keeps the written keywords and the AST keeps the partition and order lists.

The `WINDOW name AS windowSpec, ...` clause is accepted after `HAVING` in a
SELECT body and after the aggregation clause in a pipe SELECT, before the
query-level `ORDER BY`/`LIMIT`. `OVER name`, `OVER (name)`, `OVER
IDENTIFIER('name')`, and clause names all use the identifier-lite form with
single-part validation.

AST replacement: `SqlWindow` is removed. `SqlWindowSpec` is sealed over
`SqlWindowReference(name)` and `SqlWindowDefinition(partitionBy, orderBy,
frame)`. `SqlWindowFrame(kind, start, end)` holds `SqlFrameKind.rows|range` and
sealed `SqlFrameBound` nodes (`SqlUnboundedPreceding`,
`SqlUnboundedFollowing`, `SqlCurrentRow`, `SqlPreceding(value)`,
`SqlFollowing(value)`). `SqlNamedWindow(name, spec)` is the clause entry.
`SqlFunctionCall.window` is `SqlWindowSpec?`; `SqlSelect.windows` and
`SqlPipeSelect.windows` are `List<SqlNamedWindow>`. A single-bound frame keeps
`end == null`.

Parse-time validations:

| Rule | Example |
|---|---|
| Frame bounds must be literal expressions (columns, calls, and subqueries reject) | `ROWS current_date PRECEDING`, `ROWS a PRECEDING` |
| Named windows cannot repeat | `WINDOW w AS (...), w AS (...)` |
| A named-window reference must resolve in the same clause | `WINDOW w AS missing` |
| A reference cannot refer to another reference | `WINDOW w AS w1, w1 AS w2, w2 AS (...)` |
| Identifier-lite names are single-part | `OVER IDENTIFIER('a.b')` rejects; `` OVER IDENTIFIER('`a.b`') `` yields `a.b` |

`OVER w` with no matching definition is accepted; the analyzer resolves it.
Empty `OVER ()` and `WINDOW w AS ()` are accepted. The `WINDOW` clause is
implemented in a SELECT and pipe SELECT body; a second `WINDOW` clause in the
query organization remains out of scope.

Correction B: the identifier-lite check no longer returns early for `WITHIN
GROUP`, matching `AstBuilder.visitFunctionCall`. `IDENTIFIER('a b') WITHIN
GROUP (ORDER BY x)` now rejects because the literal resolves and fails.

Delta: the `window frame` cause fell from 82 to 0 and `window` from 50 to 0.
SELECT true accepts moved from 11,009 to 11,197 and SELECT false rejects from
1,152 to 964. The increment-10 residue cleared: the 10 `WITHIN GROUP` and 5
`FILTER` statements blocked by frames or named windows now parse. The remaining
9 `nulls ordering` statements were the `IGNORE NULLS` window forms; increment 27
adds the suffix and they parse.

## Lambdas and named arguments

The lexer now has `ARROW` (`->`) and `FAT_ARROW` (`=>`). Both are ordinary
entries in `sqlSymbols`, which the symbol matcher reads through its longest-match
radix trie, so `->` wins over `-` plus `>`, and `=>` wins over `=` plus `>`.
The forms stay distinct when the characters are not adjacent: `a - > b` is a
minus followed by a greater-than, `a >= b` is `GTE`, `a == b` and `a = b` are
`EQ`, and `a - - b` is two minuses. The forms are tested in `test/lexer_test.dart`.

The expression grammar adds Spark's two `primaryExpression` lambda
alternatives:

```text
identifier ARROW expression
LEFT_PAREN identifier (COMMA identifier)+ RIGHT_PAREN ARROW expression
```

The single-parameter form binds a full expression as its body, so `x -> x + 1`
is a lambda of `x + 1`, not `(x -> x) + 1`. The body is parsed at the top of the
expression ladder, so nested lambdas (`x -> y -> x + y`) and lambdas in a
`VALUES` row, a `CASE` result, a scalar subquery, a function argument, and a
named-argument value all parse. The parenthesised form is guarded by a lookahead
that requires `( identifier , identifier ... ) ->`; it therefore cannot consume
a parenthesised expression. The one-parameter `(x) -> x` spelling is not in the
grammar and rejects. Duplicate parameter names parse; the analyzer rejects them.

A parameter is the grammar's `identifier`: an unquoted word, a backticked name,
or `IDENTIFIER('...')` resolved with the single-part rule. `IDENTIFIER('a.b')`
as a parameter rejects; `` IDENTIFIER('`a.b`') `` yields `a.b`.

`functionArgument` now has both alternatives: `namedArgumentExpression` and
`expression`. The named form is `key=identifier FAT_ARROW value=expression`,
accepted in a function-call argument list and in a table-function argument
list. A named argument mixes with positional arguments and lambdas, as in
`f(1, x => y, z -> z + 1)`. Keys follow the same identifier-lite rule; a
qualified key (`a.b => 1`) rejects. Duplicate keys parse (the analyzer rejects
them), including the labelled
`UDTFForwardStateFromAnalyzeWithKwargs(argument => 1, argument => 2)`.

The table-function argument list reuses `functionArgument`, so
`variant_explode(input => parse_json(...))` and the duplicate-key UDTF call
parse. Spark's `functionTableNamedArgumentExpression` takes a
`functionTableSubqueryArgument` (`TABLE ...` with optional partitioning); that
form stays out of scope, and `tableFunctionCall` is therefore partial. A value
that is `TABLE(name)` still parses as an ordinary function call in the subset.

AST additions:

- `SqlLambda(parameters, body)` is a `SqlExpression`. The body's references stay
  `SqlColumn`; binding to the parameters is semantic, matching Spark's builder.
- `SqlNamedArgument(name, value)` is a `SqlExpression` that appears only in an
  argument list. `SqlFunctionCall.arguments` and `SqlTableFunction.arguments`
  stay `List<SqlExpression>`, so a named argument is distinguishable from a
  positional expression and from a lambda without a sealed argument type.
- The green tree wraps each parameter and key in `identifierName`, holding
  either the identifier lexeme or the `IDENTIFIER('...')` form.

Correction B: `SqlPipeSelect.toString` now includes `windows`, matching
`SqlSelect.toString`.

### Inline-table cast validation

Spark evaluates an inline table at parse time. An expression that cannot be
evaluated, or a cast whose target type rejects the value, becomes a
`ParseException` with `INVALID_INLINE_TABLE.FAILED_SQL_EXPRESSION_EVALUATION`.
The increment-11 check emulated this for a string-to-integer cast, but it ran
inside a backtrackable relation alternative: a failed check let
`VALUES(3, (cast('nan' as int)))` parse as `SqlTableFunction(VALUES, ...)`, and
`(VALUES(...)) t(a, b)` reach the same shape through the parenthesised-relation
fallback. The corpus statement was rejected only by the subquery fallback.

The fix has two parts. `VALUES` is no longer a table-function name when it is
the whole name, so a failed inline-table alternative cannot fall through to a
table function. The parenthesised relation then fails as a whole because its
inner `VALUES` cannot be a table function either. These statements now reject
with a located error, and the valid
`VALUES(3, (cast('3' as int)))` still parses:

| Statement | Result |
|---|---|
| `SELECT * FROM VALUES(3, (cast('nan' as int)))` | reject |
| `SELECT * FROM (VALUES(3, (cast('nan' as int)))) t(a, b)` | reject |
| `postgreSQL/window_part4.sql:38` (the corpus statement) | reject |
| `SELECT * FROM VALUES(3, (cast('3' as int)))` | accept |

The emulation remains narrow: only a string literal cast to an integer type is
checked. Other eager failures (`1 / 0`, `CAST('x' AS DATE)`, integer target
width and range) are not detected and still parse. The known-gaps section
records that boundary.

Delta: SELECT true accepts moved from 11,197 to 11,290 and SELECT false rejects
from 964 to 871; SELECT parity is 92.96% and overall parity is 69.87%. The
`lambda` first cause fell from 101 to 9. Three of those 9 are named-argument
statements that `tool/partial_reason.dart` still labels `lambda` because it
matches `=>`; they are blocked by the lowercase `d` literal suffix (`0.5d`).
The other 6 are 3 lambdas blocked by `ARRAY<INT>` type syntax and 3 blocked by
a row-constructor body, `(v1, v2)`. Of the 220 labelled statements that contain
`=>`, 3 remain rejected. False accepts stay 0 and the statement SHA-256 is
unchanged.

## Subscripts and field dereference

`primaryExpression` now has the two remaining postfix alternatives from the
grammar:

```text
value=primaryExpression LEFT_BRACKET index=valueExpression RIGHT_BRACKET   #subscript
base=primaryExpression DOT fieldName=identifier                            #dereference
```

Both are suffixes in the existing primary chain, so they compose with `::` and
`COLLATE` in the order written: `a[0]::int`, `a::int[0]`, `a[0] COLLATE x`,
and `a COLLATE x[0]` each parse left to right. The chain is left-associative,
so `a[0][1][2]` is three subscripts and `a[0].b.c` is two dereferences.

The subscript index is a `valueExpression`, which is the comparison level of the
ladder: `a[b = 1]` parses and `a[b AND c]` does not consume the `AND`, because
the boolean connectives sit above the value ladder. The base is any primary: a
column, a call, a parenthesised expression, a cast, a lambda body value, or a
`COLLATE` result. `a[]`, `a[ ]`, and a missing `]` are located rejections.

The dereference field is an identifier: bare, backticked, or
`IDENTIFIER('...')` with the single-part rule. A dereference on a column base
merges into the column's dotted name, matching `AstBuilder.visitDereference`'s
`UnresolvedAttribute(parts :+ field)` branch, so `(st).z` and `st.z` lower to
the same `SqlColumn(st.z)`. Any other base produces `SqlDereference`, matching
`UnresolvedExtractValue(base, Literal(field))`: `a[0].f`, `f(x).f`,
`(a + b).f`, and `a::int.f`.

The lexer adds `LEFT_BRACKET` (`[`) and `RIGHT_BRACKET` (`]`) to `sqlSymbols`
as single-character tokens. The radix-trie symbol matcher is unchanged, so the
two-character operators (`<=`, `>=`, `<>`, `!=`, `::`) and the angle brackets
of `ARRAY<INT>` type syntax are unaffected.

AST additions: `SqlSubscript(operand, index)` and `SqlDereference(base, field)`,
both `SqlExpression`. `SqlColumn` is the result of the merge rule, not a
`SqlDereference` with a column base.

The semi-structured colon path (`v:a['b']`, `#semiStructuredExtract`) was not
part of increment 13; increment 16 adds it.

Delta: the `subscript` first cause fell from 76 to 17. Those 17 are
`variant-field-extractions.sql` statements: the parse failed at the `:` in front of
the bracket and the labeller named the bracket, so no accepted SELECT statement
fails at a subscript itself. Increment 16 adds the colon path, so that cause is
now 0. Seven accepted statements with a bracket outside a string literal,
comment, or quoted identifier remain rejected: 4 DDL (`sql-udf.sql:167`, `:208`,
`:210`, `:329`, all `ARRAY<...>`/`MAP<...>` type syntax), 2 WITH
(`postgreSQL/with.sql:38-39`, CTE plus `array<Int>`), and 1 other
(`explain.sql:20`, the EXPLAIN command). The `sql-udf.sql:293` SELECT parsed
when lateral views landed in increment 33. Six
further SELECT statements contain a `[` only inside a string literal and are
blocked by unrelated features; they are not part of this count. At increment 13
SELECT true accepts moved from 11,290 to 11,364 and SELECT false rejects from
871 to 797. SELECT parity is 93.56%, query parity 91.58%, and overall parity
70.31%. The dereference-blocked `pipe-operators.sql:238` (`(st).z`) now accepts.
False accepts stay 0 and the statement SHA-256 is unchanged.

## Row constructors, PIVOT, and UNPIVOT

The row constructor is a `primaryExpression` alternative:

```text
LEFT_PAREN namedExpression (COMMA namedExpression)+ RIGHT_PAREN   #rowConstructor
```

Two or more items are required, so `(a)` stays the parenthesised expression and
`()` rejects. An item is a named expression; its alias parses and is dropped
from the AST, matching `CreateStruct` over the item expressions. The lambda
lookahead sits above this rule in the primary chain, so `(x, y) -> body` and
`(a, b) -> a + b` stay lambdas while `(x, y)` is a row constructor. The form
parses in a select item, a function argument, a `VALUES` row, an `IN` list, a
pivot value, a lambda body, a `CASE` result, and a subquery select list.
Nested constructors (`((1, 2), 3)`) and comparisons (`(1, 2) = (a, b)`) parse.

`PIVOT` and `UNPIVOT` are the remaining `relationExtension` alternatives:

```text
relation := LATERAL? relationPrimary (joinRelation | pivotClause | unpivotClause)*
pivotClause := PIVOT '(' namedExpressionSeq FOR pivotColumn IN
               '(' pivotValue (',' pivotValue)* ')' ')' (AS? identifier)?
pivotColumn := identifier | '(' identifier (',' identifier)* ')'
pivotValue := expression (AS? identifier)?
```

The fold is left to right, so `FROM a PIVOT (...) JOIN b` pivots `a` and then
joins `b`, while `FROM a JOIN b PIVOT (...)` pivots the join result and
`FROM a, b PIVOT (...)` pivots `b` only. The aggregate list needs one item; the
`FOR` column list needs one column; the `IN` list needs one value. Value
aliases, tuple `FOR` columns, and tuple values (row constructors) parse. The
clause alias is `AS? identifier` with the identifier-lite form. `PIVOT` and
`UNPIVOT` are non-reserved: `FROM t pivot` is still a table alias, and only a
following clause body (`PIVOT (` or `UNPIVOT (`/`UNPIVOT INCLUDE`/`EXCLUDE`)
starts the clause.

`UNPIVOT` has the single- and multi-value operators:

```text
unpivotClause := UNPIVOT (INCLUDE | EXCLUDE NULLS)? '(' operator ')' (AS? identifier)?
single := value FOR name IN '(' column (AS? identifier)?, ... ')'
multi  := '(' value ',' ... ')' FOR name IN '(' '(' column, ... ')' (AS? alias), ... ')'
```

The value and name columns are single identifiers with the identifier-lite
form; the unpivoted columns are multipart identifiers; the aliases are
identifiers and accept the identifier-lite form, as the two
`identifier-clause.sql` corpus statements require. `includeNulls` records
`true` for `INCLUDE NULLS`, `false` for `EXCLUDE NULLS`, and null when the
clause is absent (Spark excludes nulls by default).

Both clauses are pipe right sides: `|> PIVOT (...)` and `|> UNPIVOT (...)`. The
pipe rejects a pivot followed by an unpivot and the reverse, and two clauses of
the same kind, matching the grammar's `pivotClause unpivotClause?` /
`unpivotClause pivotClause?` alternatives, which exist to report
`unpivotWithPivotInFromClauseNotAllowedError`. The relation-extension path
allows both clauses in sequence, matching `withRelationExtensions`. The
from-clause-level pivot/unpivot pair is unreachable because the relation
extension consumes every clause before `fromClause` sees one.

AST additions:

- `SqlRowConstructor(items)` is a `SqlExpression`.
- `SqlPivot(aggregates, forColumns, values, alias)` holds `List<SqlSelectItem>`
  aggregates, `List<SqlName>` `FOR` columns, and `List<SqlPivotValue>` values;
  `SqlPivotValue(expression, alias)` is one value.
- `SqlUnpivot(includeNulls, valueColumns, nameColumn, columns, alias)` and
  `SqlUnpivotColumn(columns, alias)`.
- `SqlPivotRelation(base, pivot)` and `SqlUnpivotRelation(base, unpivot)` are
  `SqlRelation` subclasses whose `alias` is null; the clause alias lives in the
  pivot or unpivot node.
- `SqlPipePivot(pivot)` and `SqlPipeUnpivot(unpivot)` are `SqlPipeOperator`
  subclasses.

The change is additive: no existing field or node changed shape. `SqlRelation`
and `SqlPipeOperator` are sealed, so an exhaustive external switch over them
needs the new cases; adding the counting cases in `tool/measure.dart` was the
only consumer change.

Delta: the `pivot` first cause fell from 64 to 0 and `unpivot` from 11 to 0.
The row constructor accounts for the rest of the gain. It cleared the
multi-column `IN` probe `(a, b) IN (SELECT ...)` (14 statements labelled
`subquery`, 8 labelled `identifier and`, and 2 labelled `identifier or`), the
three lambda bodies that return a tuple (`mapZipWith`), the row constructor as a
function argument (`count((a, b))`: 2 labelled `unclosed functionCall` and 2
labelled `udf`), and the tuple-returning `aggregate`/`reduce` arguments (2
labelled `identifier as`); it also enables the tuple-valued pivot forms.
`lambda` fell from 9 to 6 and `subquery` from 76 to 62. SELECT true accepts
moved from 11,364 to 11,472 and SELECT false rejects from 797 to 689. SELECT
parity is 94.43%, query parity 92.43%, and overall parity 70.97%. False accepts
stay 0 and the statement SHA-256 is unchanged.

## Predicates

The predicate layer now covers the whole grammar rule:

```text
predicate := [NOT]
    BETWEEN lower AND upper
  | IN ( expression, ... ) | IN (*) | IN (query)
  | RLIKE pattern
  | (LIKE|ILIKE) (ANY|SOME|ALL) ( expression, ... )
  | (LIKE|ILIKE) pattern [ESCAPE string]
  | IS [NOT] NULL
  | IS [NOT] TRUE|FALSE|UNKNOWN
  | IS [NOT] DISTINCT FROM right
```

The layer sits above comparison, so `a = b IS NOT DISTINCT FROM c` parses as
`(a = b) IS NOT DISTINCT FROM c`, matching the grammar's
`valueExpression predicate?`.

`LIKE` and `ILIKE` share one body. The pattern is a value expression, so a
column or an arithmetic expression parses; `ESCAPE` takes a string literal that
must decode to one character. The pinned parser suite rejects `''`, `'##'`, and
`'"/'`, so the parser rejects a multi-character or empty escape too. The
quantifier is chosen by a lookahead on `(ANY|SOME|ALL) (`: `a LIKE all` is a
pattern column named `all`, while `a LIKE all (b)` is the quantified form,
because `all(b)` would otherwise be a function call and Spark's grammar
predicts the quantifier alternative.

Two empty forms are rejected. The grammar admits `IN ()` and
`(LIKE|ILIKE) (ANY|SOME|ALL) ()`, but Spark rejects them at parse time
(`INVALID_SQL_SYNTAX.EMPTY_IN_PREDICATE` for `IN ()` and
`_LEGACY_ERROR_TEMP_0064`, "Expected something between '(' and ')'", for the
empty quantified list), and the pinned corpus labels `select 1 in ()`,
`select 1 not in ()`, and the four empty quantified cases as parser rejections.
The parser rejects them with a located error, so false accepts stay 0. This
differs from the increment charter's premise that the analysis rejects the empty
lists later; the oracle shows the parser does.

`IS [NOT] TRUE|FALSE|UNKNOWN` and `IS [NOT] DISTINCT FROM right` are new tails
after `IS [NOT] NULL`. `RLIKE` is in scope for rule completeness; the accepted
corpus uses the `rlike()` function, which stays a function call.

The lexer adds `BANG` for a bare `!`. The symbol trie keeps `!=` one token.
`!expr` parses as the existing NOT prefix and lowers to `SqlUnary` with the
written operator `!`; there is no separate negation node. The infix spellings
(`a ! IN (...)`, `a ! BETWEEN ...`, `IS ! NULL`, `IS ! TRUE`) are parse
rejections under the default configuration, matching `blockBang`; they are
legal only with `spark.sql.legacy.bangEqualsNot=true`. That config region in
`predicate-functions.sql` (indices 89-93) is excluded from the labelled corpus,
and the denominator is 16,530.

AST changes:

- `SqlLike.pattern` is a `SqlExpression` (it was the unquoted string), with
  `caseInsensitive` and the decoded `escape`.
- `SqlQuantifiedLike(operand, quantifier, values, caseInsensitive, negated)`.
  `SqlQuantifier` gains `any` and `some`, which `SELECT` never produces.
- `SqlRlike(operand, pattern, negated)`.
- `SqlIsBoolean(operand, value, negated)` with
  `SqlBooleanValue.{trueValue,falseValue,unknown}`, and
  `SqlIsDistinctFrom(operand, right, negated)`.

Delta: the `predicate` first cause fell from 54 to 5. The 5 are three
`POSITION`/`SUBSTRING ... FROM` calls whose `IN`/`FROM` the labeller still reads
as a predicate, and two `IN (*)` forms. `ILIKE` fell from 46 to 0. Of the
overlapping statement counts, all accepted SELECT statements with
`IS DISTINCT FROM` (14), `IS [NOT] TRUE/FALSE/UNKNOWN` (12), a quantified
`LIKE`/`ILIKE` list (48), or `ESCAPE` (34) now parse. The last grouping residue,
`postgreSQL/groupingsets.sql:29` (`HAVING a IS DISTINCT FROM 1`), now parses, so
`case` fell from 16 to 12, and `literal` fell from 39 to 9 as non-literal LIKE
patterns stopped failing at the literal-only body. SELECT true accepts moved
from 11,472 to 11,600 and SELECT false rejects from 689 to 556 across 12,368
labelled SELECT statements. SELECT parity is 95.50%, query parity 93.48%, and
overall parity 71.76%. False accepts stay 0 and the statement SHA-256 is
unchanged.

## Semi-structured extraction

The colon path is the last `primaryExpression` postfix:

```text
primaryExpression COLON semiStructuredExtractionPath   #semiStructuredExtract
semiStructuredExtractionPath := jsonPathFirstPart (jsonPathParts)*
jsonPathFirstPart := identifier | backticked | ['string'] | [integer]
jsonPathParts     := . jsonPathIdentifier | ['string'] | [integer] | [identifier]
```

The lexer adds `COLON`. The symbol trie keeps `::` one token, and the `:`
parser also refuses a following `:`, so `a::int` still casts and `a:b` is a
path. Whitespace around the token is skipped: `a : b . c` is the path `b.c`.
A colon inside a string literal is part of the literal.

The path is a postfix in the existing primary chain, so it composes with `::`,
`[]`, `.`, and `COLLATE` in the written order: `a:b::int` casts the path result,
`a::int:b` paths a cast, `a[0]:b` subscripts then paths, and `a:b[0].c` keeps
`[0].c` in the path because the path consumes its own brackets and dots. The
base is any primary: a column, a qualified name, a call, a parenthesised
expression, a cast, a subscript, or a dereference.

The first path part is a name, a bracketed string, or a bracketed integer. A
bracketed unquoted name is legal only in a later part (`a:b[c]`), matching the
grammar's `jsonPathFirstPart`; `a:[name]` rejects. `a:`, `a:*`, and an invalid
form such as `a:.[b]` are located rejections. `:['field.name']` and a backticked
part accept.

The AST node carries the canonical Spark path and the last named element:

- `path` is the path's significant tokens concatenated (trivia dropped, so
  string interiors are preserved), prefixed `$.` for a name first part and `$`
  for a bracketed first part: `$.price`, `$['name']`, `$.metadata['version']`,
  `$.item[0].model`, `$[0].id`.
- `alias` is the decoded last named element, matching the builder's
  `Alias(node, name)`: `:price` → `price`, `:metadata.nested.level` → `level`,
  `:metadata['version']` → `version`, `:metadata.tags[0]` → `tags`,
  `` :`field.name` `` → `field.name`, and `:[0]` → null.

`SqlSemiStructuredExtract(operand, path, alias)` is a `SqlExpression`. The
written path stays in the green tree; the canonical form and alias are what the
analyzer consumes, so no structured path representation was needed.

Delta: the `symbol :` first cause fell from 38 to 18 and `subscript` from 17 to
0. The 18 remaining `symbol :` statements were geospatial casts of the form
`::GEOGRAPHY(ANY)` and `::GEOMETRY(ANY)`; the labeller read the `::` as a
colon. Increment 18 adds the geospatial type syntax, so they now parse. Of the 39 accepted `variant-field-extractions.sql` statements, 37 now
parse; the two that remain are the DDL `CREATE TEMP VIEW` (index 0) and the
`array<int>` lowercase type syntax (index 30). `select multi_field_variant:*`
stays a true reject. SELECT true accepts moved from 11,600 to 11,637 and SELECT
false rejects from 556 to 519. SELECT parity is 95.80%, query parity 93.77%, and
overall parity 71.98%. False accepts stay 0 and the statement SHA-256 is
unchanged.

## EXTRACT

`EXTRACT(field FROM source)` is its own primary expression:

```text
EXTRACT '(' field=simpleIdentifier FROM source=valueExpression ')'
```

The field is an identifier: a bare word or a backticked name. In the default
keyword mode every word keyword is an identifier, so `EXTRACT(from FROM c)` and
`EXTRACT(select FROM c)` parse. Strings and numbers reject, and
`EXTRACT(IDENTIFIER('year') FROM c)` has no `FROM` after the `IDENTIFIER(...)`
form and rejects.

The source is a `valueExpression`, the comparison level of the ladder: a
column, a call, a date/timestamp/interval literal, a cast, arithmetic, or a
negated interval. `EXTRACT(year FROM c) + 1` is the extraction plus one. There
is no unit validation: an unsupported unit such as `not_supported` parses, and
the analyzer rejects it.

The `EXTRACT` alternative is tried before the function call. `extract(a, b)` and
`extract('year', c)` stay function calls with their previous AST, and so do
`EXTRACT()` and `EXTRACT(year)`; only the `FROM`-separated form is the
expression. `EXTRACT(year FROM)`, `EXTRACT(FROM c)`, a reserved or literal
field, and a missing `)` are located rejections.

`SqlExtract(field, source)` is a `SqlExpression`, distinct from
`SqlFunctionCall` because the field is a name literal. `field` is decoded and
keeps its case; the analyzer normalizes the unit.

Correction A: the path name positions use the permissive word identifier, as
before increment 17. `SELECT v: FROM t`, `v: WHERE x`, `v: SELECT`, `v:minus`,
`v:a.from`, and `v:a[from]` parse; `` v:`from` ``, `v:['from']`, `v:join`, and
`v:a.join` also parse. The path still commits: a `.` or `[` that is not a legal
path part fails the extraction instead of becoming a dereference or subscript
on the path result, so `v:b.` and `v:b[` reject and `(v:b).c` dereferences the
parenthesised path. The canonical paths and aliases are unchanged.

Correction B: the increment-16 report listed `` :`field.name` `` as
`` $`field.name` ``; the canonical string is `` $.`field.name` ``, which the
implementation already produces.

Delta: the `EXTRACT` first cause fell from 52 to 0. `interval` fell from 33 to
19 and `typed literal` from 20 to 0, because those statements were EXTRACT calls
over interval and typed-literal sources. SELECT true accepts moved from 11,637
to 11,723 and SELECT false rejects from 519 to 433. SELECT parity is 96.50%,
query parity 94.45%, and overall parity 72.50%. False accepts stay 0 and the
statement SHA-256 is unchanged.

## Complex types

`dataType` covers the complex forms:

```text
dataType := ARRAY '<' dataType '>'
          | MAP '<' dataType ',' dataType '>'
          | STRUCT '<' complexColTypeList? '>'
          | primitiveType
complexColType := identifierName ':'? dataType (('NOT' | '!') 'NULL')? (COMMENT '...')?
identifierName := identifier | IDENTIFIER '(' stringLiteral ')'
primitiveType := ... | GEOGRAPHY '(' (integer | ANY) ')' | GEOMETRY '(' (integer | ANY) ')'
```

The angle-bracket body is required. Bare `ARRAY`, `MAP`, and `STRUCT` are not
types and reject, matching the pinned builder; `STRUCT<>` is the only empty
form. A nested bare form (`ARRAY<ARRAY>`, `MAP<INT, STRUCT>`,
`STRUCT<a: ARRAY>`) rejects for the same reason. A struct field's name is
required, so `STRUCT<INT>`, `STRUCT<INT, STRING>`, and
`STRUCT<a: INT, STRING>` reject. The name is a bare identifier (including a
keyword such as `select`), a backticked name, or a single-part
`IDENTIFIER('...')` literal: `STRUCT<IDENTIFIER('f1'): INT>` has the name `f1`,
while the multi-part `IDENTIFIER('a.b')` rejects. The colon after the name is
optional: `STRUCT<a INT>` and `STRUCT<a: INT>` are the same field. `NOT NULL`
and `! NULL` both set `notNull`; `STRUCT<a: INT NULL>` and
`STRUCT<a: INT NOT>` reject. `NOT NULL` (or `! NULL`) precedes the optional
`COMMENT '...'`; the other order rejects. The nested forms parse
(`ARRAY<MAP<STRING, ARRAY<INT>>>`), the keywords are case-insensitive
(`array<int>`), and `VARIANT` is a trivial primitive. `GEOGRAPHY` and
`GEOMETRY` take `ANY` or an SRID, in `CAST` and `::` positions.

The AST is an additive extension of `SqlType`: `elementType` for `ARRAY`,
`keyType` and `valueType` for `MAP`, `fields` (`List<SqlStructField>`) for
`STRUCT`, and `anySrid`/`srid` for the geospatial types. `SqlStructField.name`
is a required non-nullable `String`; the field also carries the type, `notNull`,
and the optional `comment`. The existing constructors, fields, equality, and
`toString` for the primitive forms are unchanged; the new fields default to
null, empty, and false. This is the API note for the increment: consumers that
construct or compare primitive `SqlType` values need no change; a consumer that
enumerates complex types can read the new fields.

Delta: the `symbol :` first cause fell from 18 to 0 (the geospatial
`::GEOGRAPHY(ANY)`/`::GEOMETRY(ANY)` casts now parse), `identifier as` fell
from 20 to 2, `array` from 25 to 15, `inline table` from 29 to 27, `case` from
12 to 10, and `lambda` from 6 to 3. The remaining `array` statements are
generator multi-alias forms (`AS (pos, val)`), the remaining `struct`
statements are the `STRUCT(...)` constructor, and the 2 `identifier as`
statements are multi-alias forms; none is a complex-type declaration. Of the
complex-type statements, all that use the type syntax now parse. SELECT true
accepts moved from 11,723 to 11,776 and SELECT false rejects from 433 to 380.
SELECT parity is 96.93%, query parity 94.87%, and overall parity 72.82%. False
accepts stay 0 and the statement SHA-256 is unchanged.

Correction A: the curated clause-word rejection from increment 17 is retracted.
`nonReserved` includes SELECT, FROM, WHERE, GROUP, HAVING, ORDER, LIMIT,
OFFSET, WINDOW, QUALIFY, CLUSTER, DISTRIBUTE, and SORT, and the default
`simpleIdentifier` accepts `nonReserved`, so every word keyword is an
identifier. The EXTRACT field and the path name positions use the permissive
word identifier again: `EXTRACT(from FROM c)`, `EXTRACT(select FROM c)`,
`SELECT v: FROM t`, `v: WHERE x`, `v: SELECT`, `v:minus`, `v:a.from`, and
`v:a[from]` parse. The path commit stays: `v:b.` and `v:b[` reject, and
`(v:b).c` dereferences the parenthesised path. The tests that asserted the
clause-word rejections are flipped to acceptance tests.

Correction B aligns the complex-type grammar with the builder: bare
`ARRAY`/`MAP`/`STRUCT` reject, `STRUCT<>` stays the only empty form, every
struct field has a name, `! NULL` is accepted alongside `NOT NULL`, and a
single-part `IDENTIFIER('...')` is a field name. The corpus contains no bare or
nameless forms, so the oracle is unchanged: 11,776 true accepts, 380 false
rejects, 0 false accepts, and the same statement SHA-256. The extended EXTRACT
word test moves the lexer's `QUALIFY` rule from implemented to tested, so the
lexer status is 278 tested, 198 implemented, 2 partial, and 4 missing; the
parser status does not move.

## Transform clauses

`transformClause` is a query-specification alternative and a distinct query
body. `SELECT TRANSFORM (...)`, `MAP ...`, and `REDUCE ...` share the clause:

```text
transformClause :=
    SELECT TRANSFORM '(' setQuantifier? expressionSeq ')'
  | MAP setQuantifier? expressionSeq
  | REDUCE setQuantifier? expressionSeq
  rowFormat? (RECORDWRITER stringLit)? USING stringLit
  (AS (identifierSeq | colTypeList | '(' (identifierSeq | colTypeList) ')'))?
  rowFormat? (RECORDREADER stringLit)?
rowFormat := ROW FORMAT SERDE stringLit (WITH SERDEPROPERTIES propertyList)?
           | ROW FORMAT DELIMITED delimiter*
delimiter := FIELDS TERMINATED BY stringLit (ESCAPED BY stringLit)?
           | COLLECTION ITEMS TERMINATED BY stringLit
           | MAP KEYS TERMINATED BY stringLit
           | LINES TERMINATED BY stringLit
           | NULL DEFINED AS stringLit
```

The body after the clause is the same as the transform alternative in
`querySpecification`: an optional FROM, WHERE, GROUP BY, HAVING, and WINDOW.
The query-level ORDER BY, LIMIT, and OFFSET stay on `SqlQuery`. `*` and
`qualifier.*` are input expressions, because the grammar's `expressionSeq`
reaches the `star` alternative.

The builder's three parse-time checks run in the parser:

| Rule | Spark source | Example |
|---|---|---|
| No `DISTINCT` or `ALL` quantifier | `AstBuilder.visitTransformClause`, `transformNotSupportQuantifierError` | `SELECT TRANSFORM(DISTINCT a, b) USING 'cat'` |
| No SERDE row format | `AstBuilder.withScriptIOSchema`, `transformWithSerdeUnsupportedError` | `ROW FORMAT SERDE '...'` |
| `LINES TERMINATED BY` is a newline | `AstBuilder.getRowFormatDelimited` | `LINES TERMINATED BY '@'` rejects; `'\n'` accepts |

An input alias (`b AS b_1`, `b b_1`) does not parse: the clause uses
`expressionSeq`, not `namedExpressionSeq`. The script and the output column
names are not validated; the analyzer resolves them.

The AST is `SqlTransform`, a `SqlQueryBody`. It carries `kind`
(`transform`/`map`/`reduce`), the expressions, the input and output
`SqlRowFormat`, the decoded `RECORDWRITER`/`USING`/`RECORDREADER` strings, the
optional output list, and the FROM/WHERE/GROUP BY/HAVING/WINDOW clauses.
`SqlTransformOutput` is sealed over `SqlTransformIdentifiers` (untyped names)
and `SqlTransformColumns` (typed `SqlTransformColumn` entries with the type,
`NOT NULL`, and `COMMENT`); `parenthesized` records the written list form.
`SqlRowFormat` is sealed over `SqlDelimitedRowFormat` (each delimiter decoded,
null when absent) and `SqlSerdeRowFormat` (serde class and properties). The
SERDE node is modelled but a successful parse never carries one, because the
builder rejects the form.

A plain `SELECT transform(...)` stays a `SqlSelect` with a `SqlFunctionCall`;
the transform alternative fails at the missing `USING` and the SELECT
alternative takes over. The same fallback makes the three builder rejections
above report as `Partial` at the leftover clause rather than a `Failure` at the
row format; they are rejections either way.

Deltas: the `transform` first cause fell from 20 to 0 and `join` from 10 to 0.
Thirty-one accepted SELECT statements in `transform.sql` parse, plus the three
`other` statements (`MAP`, `REDUCE`, and `MAP ... FROM (SELECT ...)`) and the
`WITH` body, 35 in all. SELECT true accepts moved from 12,052 to 12,083 and
SELECT false rejects from 104 to 73; WITH moved from 260/8 to 261/7; overall
true accepts moved from 12,312 to 12,347 and false rejects from 3,960 to 3,925.
SELECT parity is 99.41%, query parity 99.37%, and overall parity 76.28%. One
statement in the target set, `transform.sql:34`, also needs `LATERAL VIEW`; it
parsed when lateral views landed in increment 33. `transform.sql:21` is the
Spark rejection for `LINES TERMINATED BY '@'` and stays a rejection. False
accepts stay 0 and the statement SHA-256 is unchanged.

## Lateral views

`lateralView` is a clause after the FROM relations in a SELECT body and after
the FROM relations in a transform body:

```text
lateralView := LATERAL VIEW (OUTER)? qualifiedName '(' (expression (',' expression)*)? ')'
               tableAlias (AS? column (',' column)*)?
```

The generator is the written qualified function call with expression
arguments; the argument list may be empty. The table alias is required. The
`AS` and the column aliases are optional. The table and column names use the
identifier-lite form, so `IDENTIFIER('tbl')` and `IDENTIFIER('col')` resolve to
one part. `LATERAL VIEW` is not a join: the existing `LATERAL` join and
`SqlLateralRelation` paths are unchanged.

The AST adds `SqlLateralView(outer, generator, tableAlias, columns)` and a
`lateralViews` list on `SqlSelect` and `SqlTransform`. The generator is a
`SqlFunctionCall`; the analyzer resolves the generator and the column types.
The `sql-udf.sql:293` statement is `... EXPLODE(...) AS t`. The grammar makes
`AS` the required table name and `t` a column alias, so the parser records that
shape rather than inventing a name. `transform.sql:34`, the two-lateral-view
transform, now parses.

Deltas: the `lateral view` first cause fell from 6 to 0. The six accepted
statements parse: two in `identifier-clause.sql`, one in
`postgreSQL/aggregates_part2.sql`, one in `sql-udf.sql`, one in
`transform.sql`, and one in `udf/postgreSQL/udf-aggregates_part2.sql`.
SELECT true accepts moved from 12,083 to 12,089 and false rejects from 73 to
67; overall true accepts moved from 12,347 to 12,353 and false rejects from
3,925 to 3,919. SELECT parity is 99.46%, query parity 99.41%, and overall
parity 76.31%. False accepts stay 0 and the statement SHA-256 is unchanged.

## Table sampling

`sample` is a suffix of a table, subquery, or parenthesised relation, and a pipe
right side:

```text
sample := TABLESAMPLE (SYSTEM | BERNOULLI)? '(' sampleMethod? ')'
          (REPEATABLE '(' integerValue ')')?
sampleMethod := MINUS? (integerValue | DECIMAL_VALUE) PERCENT
              | expression ROWS
              | BUCKET integerValue OUT OF integerValue (ON (identifier | qualifiedName '(' ')'))?
              | expression
```

The `TABLESAMPLE (` lookahead commits to the sample after a relation, so a
malformed method fails the relation rather than becoming a `TABLESAMPLE` table
alias whose column list happens to parse. `FROM t TABLESAMPLE` without
parentheses stays a table alias.

The builder's checks run at parse time:

| Rule | Spark source | Example |
|---|---|---|
| A method is required | `AstBuilder.withSample`, `emptyInputForTableSampleError` | `TABLESAMPLE ()` |
| `SYSTEM` rejects `REPEATABLE` | `tableSampleSystemRepeatableError` | `SYSTEM (1 PERCENT) REPEATABLE (0)` |
| `SYSTEM` rejects `ROWS`, `BUCKET`, and bytes | `tableSampleSystemSampleMethodError` | `SYSTEM (1 ROWS)`, `SYSTEM (BUCKET 1 OUT OF 2)`, `SYSTEM (200)` |
| The fraction is on [0, 1] | `RandomSampler.roundingEpsilon` validation in `sample` | `-1 PERCENT`, `101 PERCENT`, `BUCKET 2 OUT OF 1`, `BUCKET 1 OUT OF 0` |
| Bucket `ON` is unsupported | `tableSampleByBytesUnsupportedError` | `BUCKET 1 OUT OF 2 ON c`, `ON f()` |
| Byte-length sampling is unsupported | `invalidByteLengthLiteralError` | `200`, `200b` |

Spark's builder turns the `ROWS` method into a `Limit` over the expression, so
a negative or attribute-bearing row count parses (`-1 ROWS`, `-5 ROWS`,
`x ROWS`). The fraction check allows a `1e-6` epsilon for floating-point
rounding.

The AST adds `SqlSample(type, method, seed)` with the sealed method variants
`SqlSamplePercent`, `SqlSampleRows`, `SqlSampleBucket`, and `SqlSampleBytes`;
`SqlSampleBucket.on` carries the `ON` target that the builder rejects. A sampled
relation is a `SqlSampledRelation(relation, sample)` wrapper whose alias
delegates to the inner relation, so a relation without a sample keeps its old
node. A pipe sample is `SqlPipeSample(sample)`.

Deltas: the `tablesample` first cause fell from 8 to 0. The eight accepted
statements parse: `limit.sql:6` and `pipe-operators.sql:146`, `:147`, `:148`,
`:149`, `:152`, `:153`, and `:168`. The `pipe-operators.sql:169` statement also
clears as a secondary effect; its baseline cause was `subquery`, because the
join right side is a sampled subquery. SELECT true accepts moved from 12,089 to
12,098 and false rejects from 67 to 58; WITH is unchanged at 261/7; overall
true accepts moved from 12,353 to 12,362 and false rejects from 3,919 to 3,910.
SELECT parity is 99.53%, query parity 99.49%, and overall parity 76.37%. False
accepts stay 0 and the statement SHA-256 is unchanged.

## Relation clauses

Increment 73 added the pinned relation-clause family. The forms are:

```text
STREAM multipartIdentifier streamChangesClause? optionsClause?
    identifiedByClause? watermarkClause? tableAlias
STREAM (multipartIdentifier) optionsClause? identifiedByClause?
    watermarkClause? tableAlias
STREAM tableFunctionCallWithTrailingClauses
STREAM (tableFunctionCall) identifiedByClause? watermarkClause? tableAlias

temporalClause:
    FOR? (SYSTEM_VERSION | VERSION) AS OF version
  | FOR? (SYSTEM_TIME | TIMESTAMP) AS OF valueExpression
changesClause:
    CHANGES FROM (SYSTEM_VERSION | VERSION) version
        (INCLUSIVE | EXCLUSIVE)?
        (TO (SYSTEM_VERSION | VERSION) version (INCLUSIVE | EXCLUSIVE)?)?
  | CHANGES FROM (SYSTEM_TIME | TIMESTAMP) valueExpression
        (INCLUSIVE | EXCLUSIVE)?
        (TO (SYSTEM_TIME | TIMESTAMP) valueExpression
            (INCLUSIVE | EXCLUSIVE)?)?
streamChangesClause:
    CHANGES (FROM (SYSTEM_VERSION | VERSION) version
        (INCLUSIVE | EXCLUSIVE)?)?
  | CHANGES (FROM (SYSTEM_TIME | TIMESTAMP) valueExpression
        (INCLUSIVE | EXCLUSIVE)?)?
watermarkClause:
    WATERMARK namedExpression DELAY OF interval
identifiedByClause:
    IDENTIFIED BY errorCapturingIdentifier
optionsClause:
    WITH propertyList
version:
    INTEGER_VALUE | stringLit
tableFunctionCallWithTrailingClauses:
    tableFunctionCall identifiedByClause? watermarkClause? tableAlias
```

`relationPrimary` now reaches all seven pinned alternatives. The table form is
`identifierReference temporalClause? optionsClause? sample? watermarkClause?
tableAlias`; the changelog form is `identifierReference changesClause
optionsClause? tableAlias`; the parenthesized query and relation forms take
`sample? watermarkClause? tableAlias`; the inline table is unchanged; and the
table function is `tableFunctionCallWithTrailingClauses`.

A relation-follow lookahead stands in for Spark's parse-token prediction. It
peeks the next significant token without consuming it and accepts the from-list
comma; the join keywords and `ON`/`USING`; `LATERAL`, `PIVOT`, and `UNPIVOT`;
`WHERE`, `GROUP`, `HAVING`, `QUALIFY`, `WINDOW`, `ORDER`, `CLUSTER`,
`DISTRIBUTE`, `SORT`, `LIMIT`, and `OFFSET`; the set operators; the FROM-first
body heads `SELECT`, `MAP`, and `REDUCE`; the multi-insert `INSERT`; the pipe
operators; `)`, `;`, and end of input.

The table name resolves `values` by the alternative order. A name followed by
`(` is a table function, and `VALUES (...)` is the inline table. Otherwise a
single-part `values` is the table when the next token can follow a relation:
`FROM values` is the table, `FROM values v` and `FROM values AS v` are the
table with the alias, and `FROM values VERSION AS OF 1`,
`FROM values WITH (...)`, `FROM values TABLESAMPLE ...`, and
`FROM values WATERMARK ...` take the clause. `FROM VALUES a` is the table
`VALUES` aliased `a`, and `FROM VALUES a, b` is that table followed by `b`. If
the next token cannot follow a relation, the table alternative fails and the
inline table runs: `FROM VALUES (1)`, `FROM VALUES 1`, and
`FROM VALUES 1, 2 AS t(a)` stay inline, and `FROM VALUES a b` is the inline
table `VALUES a` aliased `b`.

The stream branch applies the same check after each of its four forms. A stream
parse that leaves a token which cannot follow a relation fails, so the changelog
and table alternatives run: `FROM stream VERSION AS OF 1` is the table
`stream` with the temporal, `FROM stream CHANGES FROM VERSION 1` is the
changelog of `stream`, and `FROM stream WATERMARK ...` is the table `stream`
with the watermark. The correct stream forms stay stream: `FROM stream AS s` is
a stream of the table `AS` aliased `s` (the first pinned alternative, since `AS`
is nonReserved), `FROM stream t` is a stream of `t`, and the four `STREAM`
shapes and `STREAM t` clauses keep their current ASTs.

`version` is an integer literal or the expression grammar's `stringLit`, so
`VERSION AS OF 'a' 'b'` coalesces to `SqlVersion('ab')`; `VERSION AS OF '1'`
stays a string version, distinct from the integer `1`. A decimal or negative
version rejects.

`optionsClause` is the pinned `WITH propertyList`. It is not the DDL
`OPTIONS (...)` clause: `SqlDdlGrammar.optionsClause` stays the `OPTIONS (...)`
helper, and the matrix credits the new `WITH` rule as `optionsClause`.

`exceptClause` was already implemented for star select items and needed no
grammar change; increment 73 credits it in the matrix and names it in
`SELECT * EXCEPT (a)`.

The AST adds `SqlTemporalClause`, `SqlChangesClause` with `SqlChangesBound`,
`SqlStreamChangesClause`, `SqlWatermarkClause`, `SqlIdentifiedByClause`, and
`SqlRelationOptions`, plus `SqlVersion`. The relations are `SqlTable` with
optional `temporal` and `options` fields, `SqlChangelogRelation`,
`SqlStreamRelation`, `SqlWatermarkedRelation`, and `SqlIdentifiedByRelation`.
A relation without a new clause keeps its old node and `toString`; the probe
over the 16,928 accepted statements found 0 AST differences and 0 removals.

The disambiguation rules follow the non-reserved words:

- `FROM t VERSION` and `FROM t changes` are table aliases; the temporal and
  changelog clauses need `AS OF` or `FROM`.
- `FROM stream` is a table named `stream`; `FROM STREAM t` is the stream
  relation.
- `FROM STREAM t`, `FROM STREAM (t)`, `FROM STREAM f()`, and
  `FROM STREAM (f())` take the four pinned shapes.
- The clause order is fixed: temporal, options, sample, watermark, alias for a
  table; changes before options for a changelog; sample before watermark for
  the parenthesized forms.
- `FROM f() t` keeps the table function alias, and `FROM f() IDENTIFIED BY x`
  parses because Spark rejects the identified-by on a non-stream TVF in
  analysis, which is an accept label.

No split statement contains any of these forms. The labelled corpus and the
statement SHA-256 are unchanged, and the 16,928 accepted statements are the
same set.

## FROM-first queries

`fromStatement` is a query primary and the FROM is the first keyword:

```text
fromStatement := fromClause lateralView* fromStatementBody*
fromStatementBody := transformClause whereClause? queryOrganization
                   | selectClause lateralView* whereClause? groupByClause?
                     havingClause? windowClause? queryOrganization
```

A bare `FROM t` has no body, and a pipe can consume it
(`from t |> select 1`). The from-level lateral views are attached to the
statement; a body's lateral views are attached to its select. A body's
`queryOrganization` carries its own ORDER BY, LIMIT, and OFFSET. The transform
body has no FROM of its own: the statement's FROM is the source, and the body
keeps only the optional WHERE and organization. Several bodies retain their
source order.

The AST adds `SqlFromStatement(from, lateralViews, bodies)` with
`SqlFromSelectBody(SqlSelect, orderBy, limit, offset)` and
`SqlFromTransformBody(SqlTransform, orderBy, limit, offset)`. Both body forms
have `from == null`, because the FROM is at the statement level. Ordinary
`SELECT ... FROM ...` stays a `SqlSelect`, and a pipe over a table stays a
`SqlTableQuery`.

The implicit table alias now stops at `SELECT`, `MAP`, and `REDUCE`, which
start a FROM-statement body; an explicit `AS select` still parses. A bare
select-item alias named `select` is also rejected, so `FROM t SELECT a SELECT b`
is two bodies. `from t |> from t` stays rejected because a pipe right side
cannot be a FROM statement.

Of the 21 accepted statements, 20 parse. `transform.sql:49` still rejects
because its inner subquery contains `CLUSTER BY a`, a query-level clause that
stays out of scope; the exact blocker is the `CLUSTER BY`, not the FROM form.
The one rejected statement, `pipe-operators.sql:36` (`from t |> from t`), stays
rejected. The WITH statement at `pipe-operators.sql:271` also clears because
its CTE body and main query are FROM statements, so the WITH class moves from
261/7 to 262/6.

Deltas: WITH true accepts moved from 261 to 262 and false rejects from 7 to 6;
the `other` class moved from 3 true accepts / 482 false rejects to 23 / 462.
SELECT is unchanged at 12,098 / 58. Overall true accepts moved from 12,362 to
12,383 and false rejects from 3,910 to 3,889. SELECT parity is 99.53%, query
parity 99.49%, and overall parity 76.49%. False accepts stay 0 and the
statement SHA-256 is unchanged.

## Query-level result clauses

`queryOrganization` now covers the four result clauses in the grammar order:

```text
queryOrganization := (ORDER BY sortItem, ...)?
                     (CLUSTER BY expression, ...)?
                     (DISTRIBUTE BY expression, ...)?
                     (SORT BY sortItem, ...)?
                     (LIMIT (ALL | expression))?
                     (OFFSET expression)?
```

`ORDER BY` and `SORT BY` take sort items with the optional direction and
`NULLS FIRST`/`LAST`; `CLUSTER BY` and `DISTRIBUTE BY` take expression lists.
The clauses appear after the query body and after a fromStatement body. A pipe
uses the same organization, and the pipe's one-result-clause rule remains: a
pipe group (`ORDER BY`, `CLUSTER BY`, `DISTRIBUTE BY`, or `SORT BY`) cannot be
combined with `LIMIT` or `OFFSET` in the same pipe, while `LIMIT ... OFFSET`
stays valid.

The builder's combination matrix is enforced at parse time:

| Combination | Result |
|---|---|
| `ORDER BY` alone | accept |
| `SORT BY` alone, `DISTRIBUTE BY` alone, or `CLUSTER BY` alone | accept |
| `DISTRIBUTE BY ... SORT BY ...` | accept |
| `ORDER BY` with `CLUSTER BY`, `DISTRIBUTE BY`, or `SORT BY` | reject |
| `CLUSTER BY` with `DISTRIBUTE BY` or `SORT BY` | reject |

An ordinal in `SORT BY` is an ordinary numeric expression (`sort by 1 desc`,
`sort by 0`); no ordinal resolution happens at parse time. `ORDER BY` and
`LIMIT`/`OFFSET` combine at the query level as before.

The AST adds `clusterBy` (expressions), `distributeBy` (expressions), and
`sortBy` (sort keys) to `SqlQuery` and to the FROM-statement bodies. The pipe
adds `SqlPipeClusterBy`, `SqlPipeDistributeBy`, and `SqlPipeSortBy`; the last
carries an optional `distributeBy` list when both clauses are in one pipe
organization. A pipe written `|> SORT BY x DISTRIBUTE BY y` splits at the
grammar boundary: the pipe parses `SORT BY x`, and the outer query parses
`DISTRIBUTE BY y`, which is why the statement at `pipe-operators.sql:211` keeps
both. Queries without the clauses keep their old AST and `toString`.

Deltas: the `distribute/sort/cluster by` first cause fell from 6 to 0. The six
accepted SELECT statements parse: `order-by-ordinal.sql:8` and `:27`, and
`pipe-operators.sql:209`, `:210`, `:211`, and `:215`. `transform.sql:49` also
parses, so the `other` class gains one. SELECT true accepts moved from 12,098
to 12,104 and false rejects from 58 to 52; WITH is unchanged at 262/6; the
`other` class moved from 23/462 to 24/461. Overall true accepts moved from
12,383 to 12,390 and false rejects from 3,889 to 3,882. SELECT parity is
99.58%, query parity 99.54%, and overall parity 76.54%. False accepts stay 0
and the statement SHA-256 is unchanged.

## Inline tables

The inline-table relation now accepts the identifier-lite forms and aliased row
expressions:

- The table alias and column list use the identifier-lite form:
  `VALUES (1, 2) AS IDENTIFIER('my_table')(IDENTIFIER('c1'), IDENTIFIER('c2'))`.
  The single-part rule still rejects `IDENTIFIER('schema.table')`. A `USING`
  column list accepts the same form: `USING (IDENTIFIER('c1'))`.
- A row item is a named expression, so `VALUES ("one", 1 AS one)` and the
  multi-row forms parse. The builder strips the aliases from the row values,
  and the AST does the same; the row values stay positional.
- A function call whose name is the identifier-lite form parses:
  `IDENTIFIER('abs')(c1)` is a `SqlFunctionCall` named `abs`, and
  `VALUES(IDENTIFIER(1)())` is a call whose name is the source text `1`. The
  parser does not evaluate the name expression; a non-literal name keeps its
  source text, and the analyzer resolves or rejects it. The backticked variant
  `` `IDENTIFIER`('abs')(c1) `` is accepted the same way.
- `VALUES ... AS (c1, c2)` applies a column alias list with no table name. The
  inline table carries `columnAliases` and leaves the table alias null; a width
  mismatch rejects. The existing `AS tableAlias` and `AS tableAlias(c1, c2)`
  forms keep their `alias` shape.

The narrow eager evaluation is unchanged: only a string literal cast to an
integer type is checked. `VALUES(CAST('3' AS INT))` parses;
`VALUES(3, CAST('nan' AS INT))` rejects. Foldable failures outside that check
remain a known gap.

Deltas: the `inline table` first cause fell from 10 to 0. The ten accepted
statements parse: six in `identifier-clause.sql` (`:23`, `:88`, `:102`, `:103`,
`:121`, `:131`) and four in `inline-table.sql` (`:8`, `:24`, `:25`, `:26`).
Secondary clears also land: `identifier-clause.sql:22` (an identifier-lite
function name with a concatenated string) and the four WITH forms
`identifier-clause.sql:117`, `:118`, `:119`, and `:132` (dynamic
identifier-lite function, table, and column names). The SELECT gain is 11 and
the WITH gain is 4. SELECT true accepts moved from 12,104 to 12,115 and false
rejects from 52 to 41; WITH moved from 262/6 to 266/2; the `other` class is
unchanged at 24/461. Overall true accepts moved from 12,390 to 12,405 and
false rejects from 3,882 to 3,867. SELECT parity is 99.67%, query parity
99.66%, and overall parity 76.63%. False accepts stay 0 and the statement
SHA-256 is unchanged. The two remaining WITH false rejects are the multi-INSERT
DML bodies.

## QUALIFY

`QUALIFY booleanExpression` follows the optional `WINDOW` clause and precedes
the query organization in a select body and in a FROM-statement select body:

```text
selectClause lateralView* whereClause? groupByClause? havingClause?
windowClause? qualifyClause? queryOrganization
```

The condition is the full boolean expression, so a comparison, a window
function call, an aggregate call, and an `AND`/`OR` combination all parse. The
select aliases and window/aggregate references stay unresolved; the analyzer
resolves them. A `QUALIFY` with no expression is a located rejection.

The AST adds `SqlSelect.qualify` (`SqlExpression?`), null when the clause is
absent. `SqlSelect.toString` appends the condition only when it is present, so
existing strings are unchanged. The FROM-statement select body is a `SqlSelect`
with `from == null`, so it carries the same field.

Deltas: the `qualify` first cause fell from 7 to 0. The seven accepted
statements parse: `qualify.sql:1`, `:2`, `:4`, `:5`, `:6`, `:7`, and `:8`.
SELECT true accepts moved from 12,115 to 12,122 and false rejects from 41 to
34; WITH is unchanged at 266/2; the `other` class is unchanged at 24/461.
Overall true accepts moved from 12,405 to 12,412 and false rejects from 3,867
to 3,860. SELECT parity is 99.73%, query parity 99.72%, and overall parity
76.67%. False accepts stay 0 and the statement SHA-256 is unchanged.

## Lowercase numeric suffixes

The number token now accepts the lowercase floating suffixes `d` and `f` on an
integer, decimal, or exponent form: `1d`, `1f`, `2.1d`, `1.0d`, `1.23d`,
`0.1234567d`, `0f`, `10f`, `.10f`, and `0.10f` are one number token. The
uppercase `D`/`F` forms and the `BD`/`L`/`S`/`Y` forms keep their token and raw
text. The lowercase integer suffixes `l`, `s`, `y`, and `bd` stay identifiers
(`1l` is a name), because the corpus has no lowercase integer-suffix literal
and the signed-boundary forms (`-128y`) would need a separate signed-range
change.

The pinned results type `2.1d` as a double and `.10f` as a float, so the
lowercase `d`/`f` forms are suffixes. The parser adds only the two suffixes the
results settle.

`validateNumericLiteral` detects the suffix case-insensitively for the range
check, so `-3.4028235E39f` still rejects as a float out of range and the
uppercase integer ranges (`128Y`) are unchanged. The AST `SqlNumber` keeps the
raw text with its lowercase suffix.

Deltas: the `identifier d` first cause fell from 6 to 0. The six accepted
statements parse: four in `sql-compatibility-functions.sql` (`:4`, `:5`, `:6`,
`:7`) and two in `timestamp.sql` (`:51`, `:59`). Four secondary clears land:
three named-function-argument statements with `0.5d` values
(`named-function-arguments.sql:5`, `:6`, `:7`) and
`subquery/scalar-subquery/scalar-subquery-select.sql:11`. SELECT true accepts
moved from 12,122 to 12,132 and false rejects from 34 to 24; WITH is unchanged
at 266/2; the `other` class is unchanged at 24/461. Overall true accepts moved
from 12,412 to 12,422 and false rejects from 3,860 to 3,850. SELECT parity is
99.81%, query parity 99.79%, and overall parity 76.73%. False accepts stay 0
and the statement SHA-256 is unchanged.

## Adjacent string literals

An expression string literal is now one or more adjacent `singleStringLit`
tokens, matching `stringLit : singleStringLit+`:

```text
SELECT 'hello' 'world'
SELECT "S" "par" "k", 'S' 'par' 'k', "S" 'par' "k", 'S' "par" 'k'
SELECT 'first line'
' - next line'
' - third line'
```

The literals concatenate their decoded values. `SqlString.raw` is the
concatenation of the literal raws and `SqlString.value` is the concatenated
value; a single literal keeps its exact raw text and value. A comma, an
operator, or a clause word stops the sequence, so `'a', 'b'` is two items and
`'a' + 'b'` is a binary expression.

Whitespace and comments between two literals are skipped, because each string
token carries its own leading trivia. The pinned result for
`postgreSQL/strings.sql:1` (the "illegal comment within continuation" input)
accepts the comment and yields one string, `first line - next line - third
line`; the parser matches that result.

Deltas: the `adjacent strings` first cause fell from 5 to 0. The five accepted
statements parse: `literals.sql:28`, `:57`, `:61`, and
`postgreSQL/strings.sql:0`, `:1`. SELECT true accepts moved from 12,132 to
12,137 and false rejects from 24 to 19; WITH is unchanged at 266/2; the `other`
class is unchanged at 24/461. Overall true accepts moved from 12,422 to 12,427
and false rejects from 3,850 to 3,845. SELECT parity is 99.85%, query parity
99.83%, and overall parity 76.76%. False accepts stay 0 and the statement
SHA-256 is unchanged.

## Identifier-lite qualified names

`multipartIdentifier` parts are `errorCapturingIdentifier`, and
`strictIdentifier` includes the `IDENTIFIER('...')` literal. A dotted name now
accepts a bare, backticked, or identifier-lite part at each position:

```text
SELECT * FROM IDENTIFIER('s').IDENTIFIER('tab')
SELECT * FROM IDENTIFIER('s').tab
SELECT IDENTIFIER('a').b.IDENTIFIER('c')
```

The literal part keeps the single-part rule: `IDENTIFIER('a.b')` is not one
part, so it does not split a dotted chain. Where only one part is allowed (an
alias, a lambda parameter, a named-argument key, or a window name), the inner
dot still rejects. The decoded parts go into `SqlName`, `SqlTable`, and
`SqlColumn`; both `IDENTIFIER('s').IDENTIFIER('tab')` and
`IDENTIFIER('s').tab` yield the name `s.tab`.

A literal whose close paren is not the next token, or whose content is not one
part, is not a name part: `IDENTIFIER('A' || 'BC')` stays a table function and
`IDENTIFIER('a.b')` keeps its existing parse.

Deltas: `symbol .` fell from 2 to 0. `identifier-clause.sql:126` and `:127`
parse as `SqlTable(s.tab)`. Ten existing accepted identifier-lite references
change from a function-call, table-function, or dereference shape to
`SqlColumn` or `SqlTable`: `identifier-clause.sql:2`, `:5`, `:6`, `:15`,
`:118`, `:119`, `:122`, `:125`, `:177`, and `:235`. No ordinary multipart name
changes; an AST diff over the 12,436 baseline `Success` statements found changes
only in those ten. SELECT true accepts moved from 12,144 to 12,146 and false
rejects from 12 to 10; WITH is unchanged at 266/2; the `other` class is
unchanged at 24/461. Overall true accepts moved from 12,434 to 12,436 and false
rejects from 3,838 to 3,836. SELECT parity is 99.92%, query parity 99.91%, and
overall parity 76.81%. False accepts stay 0 and the statement SHA-256 is
unchanged.

## Parameter markers

Increment 75 added the pinned parameter forms:

```text
namedParameterMarker : COLON simpleIdentifier
parameterMarker      : namedParameterMarker | QUESTION
constant             : NULL | QUESTION | namedParameterMarker | interval
                     | literalType singleStringLitWithoutMarker
                     | number | booleanValue | stringLit
integerValue         : INTEGER_VALUE | parameterMarker
singleStringLit      : singleStringLitWithoutMarker | parameterMarker
```

`SELECT ?` and `SELECT :param` both parse; the colon form is distinct from the
`a:b` postfix path and from `::`. They lower to `SqlParameterMarker`, with
`kind: positional` or `kind: named` and the decoded name. `SELECT a = ?`,
`SELECT a LIKE ?`, `SELECT ? + 1`, and `LIMIT ?` use the ungated `constant`
form.

The flags are parser configuration, not SQL settings, and have the pinned
defaults: `parameter_substitution_enabled` true, `double_quoted_identifiers`
false, and `legacy_identifier_clause_only` false. They are public through
`parseSql(source, flags: const SqlParserFlags(...))`; `SqlParserFlags` has
value equality for the grammar cache. `SQL_standard_keyword_behavior` is not
exposed: the ANSI non-reserved list is the 345-alternative `ansiNonReserved`
rule, which the matrix keeps out of scope, and the parser has no keyword table
to model it. With substitution off, the constant forms still parse; the gated
`parameterMarker` uses reject:

| Context | Rule | Marker |
|---|---|---|
| `CLUSTERED BY (a) INTO ? BUCKETS` | `integerValue` | `SqlBucketSpec.bucketsParameter` |
| `TABLESAMPLE (BUCKET ? OUT OF ?)` | `integerValue` | `SqlSampleBucket.numeratorParameter` / `denominatorParameter` |
| `TABLESAMPLE (...) REPEATABLE (?)` | `integerValue` | `SqlSample.seedParameter` |
| `VERSION AS OF ?` / `:v` | version `stringLit` | `SqlVersion.parameter` |
| `WITH (k = ?)` | property `stringLit` | `SqlSerdeProperty.valueParameter` |
| `INTERVAL ? DAY` | interval `stringLit` | `SqlIntervalPart.valueParameter` |

The constant, interval, and property string positions use the pinned
`stringLitParser` (`singleStringLit+`), so adjacent literals coalesce and a
marker is represented rather than dropped: `SELECT 'a' ?` and `SELECT ? 'a'`
lower to `SqlStringLit` with the parts in order, `INTERVAL '1' '2' DAY` keeps
the joined value, and `WITH (k = 'a' 'b')` stores `ab`. A lone `?` stays the
constant marker alternative; `SELECT ?` is `SqlParameterMarker`.

Typed literals use `singleStringLitWithoutMarker`, so `DATE ?`, `TIMESTAMP ?`,
and `DECIMAL ?` reject while `DATE 'x'` still parses. The parameter-free fields
keep their old values and `toString`; each int or String field above gained a
sibling marker field rather than a silent drop.
`VERSION AS OF 'a' 'b'` still coalesces to `SqlVersion('ab')` and
`VERSION AS OF '1'` stays a string version; `1.5` and `-1` still reject.
The parameter marker is a `SqlExpression`, so `expressionKinds`/`lowerExpression`
carry it through nested contexts.

## Quoted identifiers

`quotedIdentifier` is a backticked name, or a double-quoted name when
`double_quoted_identifiers` is true:

```text
quotedIdentifier : BACKQUOTED_IDENTIFIER
                 | {double_quoted_identifiers}? DOUBLEQUOTED_STRING
```

The double-quoted gate applies to both sides of the token. With the flag on,
`SELECT "x"` is the quoted identifier (a column), `DATE "x"` rejects, and
`AS "x"`, `FROM t "x"`, and `USE SCHEMA "not_exist"` accept and decode to `x`.
With the flag off, `SELECT "x"` is a string and the identifier positions
reject. The decoded name is the current `SqlName`/identifier value, so no AST
changes.

`strictIdentifier` is `IDENTIFIER`, `quotedIdentifier`, the gated
`IDENTIFIER('...')` literal, `ansiNonReserved`, and `nonReserved`;
`simpleStrictIdentifier` is the same without the literal. Increment 75 credited
`strictIdentifier` 5/5 and `simpleStrictIdentifier` 4/4 after that audit.
With `legacy_identifier_clause_only` true, `IDENTIFIER('...')` rejects in the
alias, identifier-name, and qualified-name positions; the expression's
`IDENTIFIER('...')(args)` function form keeps its own behavior.

Relation table, changelog, and stream names use the same permissive
`qualifiedNameParser`/`identifier` as the expressions and the DDL/USE names:
the strict-non-reserved words are valid parts, and the quoted and
`IDENTIFIER('...')` forms stay valid. `FROM a.join`, `FROM left`, `FROM join`,
and `STREAM a.join` parse. The aliases are the exception: `tableAlias` uses the
strict identifier, so `AS join` and `AS left` reject. The stream/table
continuation is decided by a lookahead. `FROM stream SELECT 1`,
`FROM stream MAP(...)`, and `FROM stream REDUCE(...)` are the table `stream`
with the FROM-first body. `FROM stream JOIN t ON true` and
`FROM stream JOIN t USING (a)` are the table `stream` joined to `t`; at the
end of the relation, `FROM stream JOIN t` and `FROM STREAM JOIN t` are the
stream of `JOIN` aliased `t`, and `FROM STREAM JOIN` is the stream of `JOIN`.
`FROM stream WHERE true` stays the stream of `WHERE` aliased `true`,
`FROM stream UNION SELECT 1` is the table stream unioned with the select, and
`FROM stream |> SELECT *` is the table stream piped. The 16,928-statement
probe is unchanged.

`query : ctes? queryTerm queryOrganization` was audited 1/1: the CTE prefix
(including `RECURSIVE` and `MAX RECURSION LEVEL`), the body, and the
organization are implemented; `queryTerm` stays its own rule and is not
counted in `with`.

## Multi-expression calls and the all column

Spark's `functionArgument` is `expression | namedArgumentExpression`, and
`expression` includes `*` and `qualifier.*`. A call therefore takes any number
of arguments, each of which may be a star:

```text
SELECT count(a, b), count(DISTINCT a, b)
SELECT count(testData.*, testData.*), count(DISTINCT testData.*, testData.*)
SELECT concat_ws(',', *)
```

A single `*` or `qualifier.*` argument keeps `SqlFunctionCall.star` true with an
empty `arguments` list, as before. A star in a comma-separated list is an
ordinary argument: `star` is false and `arguments` holds `SqlStar` values with
their qualifiers. `count(a, b)` is a `SqlFunctionCall` with two `SqlColumn`
arguments and `distinct` false; `count(DISTINCT a, b)` sets `distinct` true. No
new AST node is needed.

`selectClause` takes `ALL` as the quantifier unless a comma follows. With a
comma, `all` is the first select item:

```text
SELECT all, city, count(*) FROM t GROUP BY all, city
SELECT ALL city FROM t
```

The first form has `SqlQuantifier.none` and `SqlColumn(all)`; the second has
`SqlQuantifier.all` and `SqlColumn(city)`. A word after `ALL` that is not a
comma leaves the quantifier in place, so `SELECT all FROM t` keeps the parse it
had before this increment.

Deltas: `unclosed selectItem` fell from 3 to 0 and `udf` from 2 to 0. The five
target statements parse: `count.sql:3`, `count.sql:4`, `udf/udf-count.sql:3`,
`udf/udf-count.sql:4`, and `group-by-all.sql:3`. Two more labelled accepts clear
as direct consequences of the same grammar: `selectExcept.sql:31`
(`concat_ws(',', *)`) because a star can now follow a comma in an argument list,
and `order-by-all.sql:17` because its outer select list starts with
`SELECT all,`. `order-by-all.sql:17` carried a `subquery` first cause, but its
subquery already parsed; the outer select item was the blocker, so this is not a
subquery implementation. SELECT true accepts moved from 12,137 to 12,144 and
false rejects from 19 to 12; WITH is unchanged at 266/2; the `other` class is
unchanged at 24/461. Overall true accepts moved from 12,427 to 12,434 and false
rejects from 3,845 to 3,838. SELECT parity is 99.90%, query parity 99.89%, and
overall parity 76.80%. False accepts stay 0 and the statement SHA-256 is
unchanged.

## IN with a wildcard list

Spark's `IN` list is `LEFT_PAREN expression (COMMA expression)* RIGHT_PAREN`,
and `expression` includes the star forms, so `expr [NOT] IN (*)` is a predicate
with one star item:

```text
SELECT 5 IN (*) FROM v1
SELECT 1 FROM v1 WHERE 4 IN (*)
```

`SqlIn.values` holds the existing `SqlStar` node, the dedicated wildcard
expression, so the AST records the wildcard and does not invent a column or a
literal. `negated` carries `NOT`. The star must be the sole item and its close
paren must be a real token, so `IN ()`, `IN (*, 1)`, and the quantified
`LIKE ANY (*)` stay rejected. The existing star expression also admits a
qualified star and its optional `EXCEPT` list. A plain list and the subquery
form keep their current `SqlIn` and `SqlInSubquery` shape.

Deltas: `predicate` fell from 2 to 0. `selectExcept.sql:35` and `:39` parse.
SELECT true accepts moved from 12,146 to 12,148 and false rejects from 10 to 8;
WITH is unchanged at 266/2; the `other` class is unchanged at 24/461. Overall
true accepts moved from 12,436 to 12,438 and false rejects from 3,836 to 3,834.
SELECT parity is 99.94%, query parity 99.92%, and overall parity 76.83%. False
accepts stay 0 and the statement SHA-256 is unchanged.

## The remaining SELECT singletons

Five of the six single-statement SELECT causes are parser forms, each
independent:

- **Identifier-lite table-function name.** `functionName` includes
  `IDENTIFIER(expression)`. The ordinary `IDENTIFIER('arg')` table function is
  tried first, so a single argument list keeps its old shape. When the ordinary
  form fails and another `(` follows, the identifier-lite name form parses
  `SELECT * FROM IDENTIFIER('ra' || 'nge')(0, 1)`: the name is the written
  expression source text `'ra' || 'nge'` and the arguments are `0, 1`.
  `IDENTIFIER('range')(0, 1)` resolves the name `range`.
- **Identifier-lite alias.** `AS` takes an `identifierName`, so
  `SELECT 1 AS IDENTIFIER('col1')` is the item `1` with alias `col1`. The
  single-part rule still rejects `AS IDENTIFIER('a.b')`.
- **Pipe `AGGREGATE group by`.** The pipe aggregate grammar makes the
  expression list optional, and `by` is a non-reserved word, so
  `table other |> aggregate group by` parses as `group` with bare alias `by`
  and an empty grouping list. This matches the pinned analysis error, which
  reports the unresolved column `group`. `aggregate group by a` still parses as
  a node with no items and grouping `[a]`.
- **Repeated pipe `WINDOW` clauses.** The pipe SELECT right side parses
  `windowClause*`; the builder rejects the second clause at analysis, but the
  parser accepts it. Both clauses are lowered into `windows` in source order. A
  single clause keeps its existing shape.
- **Parenthesized star.** `(*)` is a parenthesized star expression, lowered to
  `SqlStar`; `SELECT *` keeps `SqlStarItem`.

Deltas: five of the six statements parse. `identifier-clause.sql:1` remains
blocked: it is a Hive variable template (`SET hivevar:colname = 'c'` then
`${colname}`) that Spark substitutes before parsing. That is a session
substitution feature, not a parser form, so it is recorded as a known gap. SELECT
true accepts moved from 12,148 to 12,153 and false rejects from 8 to 3; WITH is
unchanged at 266/2; the `other` class is unchanged at 24/461. Overall true
accepts moved from 12,438 to 12,443 and false rejects from 3,834 to 3,829.
SELECT parity is 99.98%, query parity 99.96%, and overall parity 76.86%. No
already-accepted statement changed its AST: a diff over the 12,440 baseline
`Success` statements found 0 changes. False accepts stay 0 and the statement
SHA-256 is unchanged.

## Parenthesized joins with a subquery input

A parenthesized relation whose first relation is an aliased subquery now
parses:

```text
select * from ((select f1/2 as x from int4_tbl) ss1
               join int4_tbl i4 on x = f1) j,
   lateral (select x) ss2(y)
```

The subquery-relation branch requires a real close paren now. When the alias
follows the subquery inside the outer parentheses, that branch fails and the
parenthesized-relation branch parses the join and then the alias `j`. The AST is
`SqlAliasedRelation(SqlJoin(inner, SqlSubquery(... AS ss1), SqlTable(... AS
i4), ON ...) AS j)`, followed by `SqlLateralRelation(SqlSubquery(... AS
ss2(y)))`. A bare subquery relation and a plain parenthesized join keep their
existing shapes.

Deltas: `subquery` fell from 2 to 0. `postgreSQL/join.sql:180` and
`udf/postgreSQL/udf-join.sql:178` parse. SELECT true accepts moved from 12,153
to 12,155 and false rejects from 3 to 1; WITH is unchanged at 266/2; the `other`
class is unchanged at 24/461. Overall true accepts moved from 12,443 to 12,445
and false rejects from 3,829 to 3,827. SELECT parity is 99.99%, query parity
99.98%, and overall parity 76.87%. No existing subquery shape changed: an AST
diff over the 12,445 baseline `Success` statements found 0 changes. False
accepts stay 0 and the statement SHA-256 is unchanged. The remaining SELECT
false reject is the blocked Hive variable template.

## CREATE TABLE, CREATE VIEW, CREATE FUNCTION, CREATE SCHEMA, ALTER, and DROP foundation

The DDL subset is:

```text
CREATE [TEMPORARY|TEMP] [EXTERNAL] TABLE [IF NOT EXISTS] name
    [(tableElement, ...)]
    [USING provider]
    (OPTIONS (key value, ... | key = expression, ...) |
     PARTITIONED BY (field, ...) |
     SKEWED BY (name, ...) ON ((constant, ...) | ((constant, ...), ...))
         [STORED AS DIRECTORIES] |
     CLUSTER BY (name, ...) |
     CLUSTERED BY (name, ...) [SORTED BY (...)] INTO n BUCKETS |
     ROW FORMAT ... | STORED AS|BY ... |
     LOCATION '...' | COMMENT '...' | DEFAULT COLLATION name |
     TBLPROPERTIES (...))*
    [AS? query]

tableElement := column type colDefinitionOption* | tableConstraintDefinition
colDefinitionOption := NOT NULL | DEFAULT expression |
    GENERATED ALWAYS AS (expression) |
    GENERATED (ALWAYS | BY DEFAULT) AS IDENTITY
        [(START WITH value | INCREMENT BY value)*] |
    COMMENT '...' | columnConstraintDefinition
columnConstraintDefinition := (CONSTRAINT name)?
    (CHECK (expression) | UNIQUE | PRIMARY KEY | REFERENCES name [(cols)])
    (ENFORCED | NOT ENFORCED | RELY | NORELY)*
tableConstraintDefinition := (CONSTRAINT name)?
    (CHECK (expression) | (UNIQUE | PRIMARY KEY) (cols) |
     FOREIGN KEY (cols) REFERENCES name [(cols)])
    (ENFORCED | NOT ENFORCED | RELY | NORELY)*

CREATE INDEX [IF NOT EXISTS] name ON [TABLE] name [USING type]
    (column [OPTIONS (...)], ...) [OPTIONS (...)]

CREATE TABLE [IF NOT EXISTS] name LIKE source
    [USING provider] [LOCATION '...'] [TBLPROPERTIES (...)]

CREATE [OR REPLACE] [(GLOBAL? TEMPORARY)] VIEW [IF NOT EXISTS] name
    [(name [COMMENT '...'], ...)]
    (COMMENT '...' | WITH SCHEMA (BINDING | COMPENSATION | EVOLUTION |
     TYPE EVOLUTION) | DEFAULT COLLATION name | TBLPROPERTIES (...))*
    AS query

CREATE [OR REPLACE] [GLOBAL] TEMPORARY VIEW name [(colTypeList)]
    USING provider [OPTIONS (...)]

CREATE [OR REPLACE] [TEMPORARY] FUNCTION [IF NOT EXISTS] name
    AS 'class' [(USING resource, ...)]

CREATE [OR REPLACE] [TEMPORARY] FUNCTION [IF NOT EXISTS] name
    (parameter type [NOT NULL] [DEFAULT expression] [COMMENT '...'], ...)
    [RETURNS (dataType | TABLE [(colTypeList)])]
    [LANGUAGE SQL | SPECIFIC name | DETERMINISTIC | NOT DETERMINISTIC |
     NO SQL | CONTAINS SQL | READS SQL DATA | MODIFIES SQL DATA |
     RETURNS NULL ON NULL INPUT | CALLED ON NULL INPUT | COMMENT '...' |
     SQL SECURITY INVOKER | SQL SECURITY DEFINER | DEFAULT COLLATION name]*
    RETURN (query | expression)

CREATE SCHEMA|DATABASE [IF NOT EXISTS] name
    (COMMENT '...' | LOCATION '...' | DEFAULT COLLATION name |
     WITH (DBPROPERTIES | PROPERTIES) (...))*

ALTER TABLE name RENAME TO newName
ALTER TABLE name RENAME COLUMN old TO new
ALTER TABLE name CHANGE [COLUMN] column TYPE type [COMMENT '...']
ALTER TABLE name CHANGE [COLUMN] column (COMMENT '...' | FIRST | AFTER name)
ALTER TABLE name ALTER COLUMN column (TYPE type | COMMENT '...' | FIRST |
    AFTER name | (SET|DROP) [NOT] NULL | SET DEFAULT expression |
    DROP DEFAULT)
ALTER TABLE name ADD COLUMN|COLUMNS (column type [NOT NULL] [DEFAULT expr]
    [COMMENT '...'] [FIRST | AFTER name], ...)
ALTER TABLE name DROP COLUMN|COLUMNS [IF EXISTS] (column, ...)
ALTER TABLE name SET|UNSET TBLPROPERTIES [IF EXISTS] (...)
ALTER TABLE name [PARTITION (...)] SET LOCATION '...' | SET SERDE '...'
    [WITH SERDEPROPERTIES (...)] | SET SERDEPROPERTIES (...)
ALTER TABLE name ADD [IF NOT EXISTS] PARTITION (...) [LOCATION '...'], ...
ALTER TABLE name PARTITION (...) RENAME TO PARTITION (...)
ALTER VIEW name AS? query | WITH SCHEMA (BINDING | COMPENSATION | EVOLUTION |
    TYPE EVOLUTION) | SET|UNSET TBLPROPERTIES [IF EXISTS] (...)
ALTER SCHEMA|DATABASE name SET|UNSET (DBPROPERTIES | PROPERTIES) (...)
ALTER SCHEMA|DATABASE name SET LOCATION '...' | DEFAULT COLLATION name

DROP TABLE [IF EXISTS] name [PURGE]
DROP VIEW [IF EXISTS] name
DROP [TEMPORARY] FUNCTION [IF EXISTS] name
DROP SCHEMA|DATABASE [IF EXISTS] name [CASCADE|RESTRICT]
DROP TEMPORARY VARIABLE|VAR [IF EXISTS] name
```

The table name, view name, function name, schema or database name, and DROP
object name are multipart names, so the identifier-lite parts work. An
`IDENTIFIER(expression)` name is accepted as a
whole name: a string literal splits on dots, and a non-literal expression keeps
its source text. A temporary view name is unqualified, so a dotted temporary
view name is rejected. The view flags are `(GLOBAL? TEMPORARY)?`: `GLOBAL`
requires `TEMPORARY`, and both `TEMPORARY` and `TEMP` are accepted. The function
flags are `[OR REPLACE] [TEMPORARY]`; a temporary function name is unqualified,
so a dotted temporary function name is rejected by the same rule as
`DROP TEMPORARY FUNCTION`. The view
clauses before `AS` are accepted in any order: `COMMENT`, `WITH SCHEMA`,
`DEFAULT COLLATION`, and `TBLPROPERTIES`. The datasource temporary view is
`CREATE [OR REPLACE] [GLOBAL] TEMPORARY VIEW name [(colTypeList)]
USING provider [OPTIONS (...)]`: `TEMPORARY` (or `TEMP`) is required, `GLOBAL`
requires it, the column list is the shared `colTypeList`, the provider is a
multipart name, and `OPTIONS` is the shared property list. It has no `AS` body
and no `IF NOT EXISTS`. The table element list holds columns and
table constraints. A column accepts `NOT NULL`, `DEFAULT expression`,
`GENERATED ALWAYS AS (expression)`, `GENERATED (ALWAYS | BY DEFAULT) AS
IDENTITY [(START WITH value | INCREMENT BY value)*]`, `COMMENT`, and column
constraints in any order; a string type keeps its `COLLATE name`. A column
constraint is an optional `CONSTRAINT name` followed by `CHECK (expression)`,
`UNIQUE`, `PRIMARY KEY`, or `REFERENCES name [(columns)]`, with `ENFORCED`,
`NOT ENFORCED`, `RELY`, and `NORELY` characteristics. A table constraint is
the same shape with `FOREIGN KEY (columns) REFERENCES ...` and the table-level
`UNIQUE`/`PRIMARY KEY (columns)`. The table clauses are the pinned free-order
`createTableClauses*` loop: `OPTIONS` (string or expression values),
`PARTITIONED BY`, `SKEWED BY ... ON (...)` with flat or nested constant lists
and `STORED AS DIRECTORIES`, `CLUSTER BY`, `CLUSTERED BY ... INTO n BUCKETS`,
`ROW FORMAT`, `STORED AS|BY`, `LOCATION`, `COMMENT`, `DEFAULT COLLATION`, and
`TBLPROPERTIES`, in any order before the optional `AS query`. `CREATE INDEX`
uses the `multipartIdentifierPropertyList` column list, with a per-column and a
trailing `OPTIONS` property list. The `LIKE`
form carries the source name and the `USING`, `LOCATION`, and
`TBLPROPERTIES` clauses; the row-format and file-format clauses are outside the
subset. The namespace
clauses are accepted in any order and may repeat, matching the grammar's
`(commentSpec | locationSpec | collationSpec |
(WITH (DBPROPERTIES | PROPERTIES) propertyList))*`; the AST keeps the first
`COMMENT`, `LOCATION`, and `DEFAULT COLLATION` and every property entry. Only the
`SCHEMA` and `DATABASE` spellings are accepted; `NAMESPACE` is not.

The AST adds `SqlCreateTable`, `SqlCreateTableLike`, `SqlCreateView`,
`SqlCreateTempView`, `SqlCreateFunction`, `SqlCreateSchema`, `SqlAlterTable`,
`SqlAlterView`, `SqlAlterSchema`, and
`SqlDrop` under
`SqlDdl`.
The table carries the name, flags, columns (`SqlColumnDefinition`), provider,
comment, location, `collation`, properties, options, partition fields
(`SqlPartitionColumn`
or `SqlPartitionTransform`), the bucket specification (`SqlBucketSpec` with
`SqlBucketSort` keys), and the query. A column carries `defaultExpression` when
a `DEFAULT` option was written. `SqlCreateTableLike` carries the target name,
`IF NOT EXISTS`, the source name, the provider, location, and properties. The view carries the name, flags, columns
(`SqlViewColumn`), comment, `schemaMode`, `collation`, `properties`, and query.
`SqlCreateTempView` carries the name, `OR REPLACE`, `GLOBAL`, the typed columns
(`SqlColumnDefinition`), the provider, and the options; it has no query.
`SqlCreateFunction` carries the name, `OR REPLACE`, `TEMPORARY`,
`IF NOT EXISTS`, the decoded `AS 'class'` name, the `USING` resources, the SQL
UDF parameters (`SqlFunctionParameter` with `NOT NULL`, `DEFAULT`, and
`COMMENT`), the `RETURNS` clause (`SqlFunctionTypeReturn` or
`SqlFunctionTableReturn`, with `inferred` when the table column list is
omitted), the routine characteristics (`SqlRoutineCharacteristic`), and the
`RETURN` body (`SqlFunctionQueryBody` or `SqlFunctionExpressionBody`).
`SqlCreateSchema` carries the name, the `SqlNamespaceKind` (`schema` or
`database`), `IF NOT EXISTS`, the decoded `COMMENT`, `LOCATION`, and
`DEFAULT COLLATION`, and the `WITH (DBPROPERTIES | PROPERTIES)` entries.
`SqlAlterTable` carries the name and one operation: a new name, a renamed
column, a list of column actions, added or dropped columns, added or renamed
partitions, table properties, a location, or a serde. `SqlAlterView` carries the
name and a query, a schema mode, or view properties. `SqlAlterSchema` carries
the name, the namespace kind, and the set/unset-properties, location, or
collation operation.
`SqlDrop` carries the object kind, name, `IF EXISTS`, `PURGE`, `TEMPORARY`, and
the `CASCADE`/`RESTRICT` choice. `SqlParsed.ddl` carries the DDL AST;
`SqlParsed.ast` stays the query AST. The document parser tries the DDL subset
first and then the query, so a query statement keeps its path and AST.

Subset size: **2,055** of the 2,075 labelled DDL statements (2,079 minus the 4
config-variant schema-binding statements): 1,933 earlier `CREATE`/`DROP`
statements, **72 `ALTER` statements** (55 `ALTER TABLE`, 14 `ALTER VIEW`, and
3 `ALTER SCHEMA`), **26 `CREATE SCHEMA`/`DATABASE` statements**,
**10 datasource temporary views**, and **12 `CREATE TABLE` statements**. The
table
forms are 7 renames (6 table and
1 partition), 2 column renames, 17 column actions, 15 add-column statements, 1
drop-column, 7 table-property statements, 1 serde-properties, 3 add-partition,
1 partition set-location, and 1 table set-location by partition. The view forms
are 8 query bodies, 4 `WITH SCHEMA` modes, and 2 property statements. The three
schema forms are set properties, set location, and default collation. The
namespace forms are 21 plain, 3 with `IF NOT EXISTS`, 1 with
`DEFAULT COLLATION`, and 1 with an identifier-lite name. The DDL class has **no
false rejects**: all 2,055 Spark-accepted statements parse, and all 20 Spark
rejects stay rejected. That closes the DDL class at 2,055 true accepts, 20 true
rejects, and parity 100.00%. Deltas: DDL true accepts 2,052 -> 2,055; overall
true accepts 14,497 -> 14,500 and false rejects 1,775 -> 1,772; DDL parity
99.86% -> 100.00%, overall parity 89.27% -> 89.29%. The query class is
unchanged.

## REPLACE TABLE

Increment 71 added the pinned `#replaceTable` alternative:

```text
REPLACE TABLE name [(columns)] [USING provider] [OPTIONS (...)]
    [PARTITIONED BY (field, ...)]
    [CLUSTERED BY (name, ...) [SORTED BY (name [ASC | DESC], ...)]
        INTO n BUCKETS]
    [COMMENT '...'] [DEFAULT COLLATION name] [LOCATION '...']
    [TBLPROPERTIES (...)] [AS? query]
```

The header and the table definition reuse the `CREATE TABLE` rules. The
`REPLACE TABLE` form accepts the same shared free-order `createTableClauses*`
loop as `CREATE TABLE`, including `OPTIONS`, `PARTITIONED BY`, `SKEWED BY`,
`CLUSTER BY`, `CLUSTERED BY ... INTO n BUCKETS`, `ROW FORMAT`, `STORED
AS|BY`, `COMMENT`, `DEFAULT COLLATION`, `LOCATION`, `TBLPROPERTIES`, and the
trailing query. The pinned
`(CREATE OR)? REPLACE TABLE` header also allows `CREATE OR REPLACE TABLE`;
that spelling is outside this increment and rejects. `SqlCreateTable` carries
a `replace` flag, false for every `CREATE TABLE`; the rest of the node is
unchanged.

The labelled statement is
`REPLACE TABLE IDENTIFIER('identifier_clauses.' || 'tab')(c1 INT) USING CSV`;
it parses with one column, the `CSV` provider, and `replace: true`. No oracle
statement uses a `REPLACE TABLE` clause beyond that form.

## INSERT family

The single-insert DML subset is:

```text
[WITH [RECURSIVE] cte, ...]
INSERT INTO|OVERWRITE [TABLE] name
    [PARTITION (name [= value], ...)]
    [IF NOT EXISTS]
    [(column, ...) | BY NAME]
    (VALUES (...), ... | query)
```

`INSERT INTO cte_tbl WITH s AS (SELECT 1) SELECT * FROM s` keeps the CTE on the
source query; `WITH s AS (...) INSERT ...` keeps it on the insert. The target
name is the identifier-lite or multipart name. The AST adds `SqlDml` and
`SqlInsert` with the INTO/OVERWRITE flag, target, partition spec, column list,
`IF NOT EXISTS`, `BY NAME`, the CTE prefix, and the source query.
`SqlParsed.dml` carries it; `ast` and `ddl` stay null for an insert.

Subset: the 866 insert forms of the 869 labelled DML statements: 862
`INSERT` and 4
`WITH ... INSERT`. Of the 866, 844 contain `VALUES`, 23 contain a `SELECT`
source, and 4 contain a `PARTITION` spec; the counts overlap because a source
can contain a `VALUES` subquery. The remaining 3 DML statements are the
`DELETE`, `UPDATE`, and `MERGE` forms of the section after next. The
multi-insert form is the next section. No oracle statement uses
`INSERT OVERWRITE`, a column list, `IF NOT EXISTS`, `BY NAME`, or `REPLACE`;
those forms have unit coverage. Increment 80 completed the pinned
`insertInto` six alternatives: the table heads accept `WITH SCHEMA EVOLUTION`,
`WITH (...)`, a target alias, and `BY NAME`; `REPLACE WHERE|ON` and `REPLACE
USING` are `SqlInsertReplaceCondition` and `SqlInsertReplaceUsing`; and
`INSERT OVERWRITE [LOCAL] DIRECTORY` is `SqlInsertDirectory` with an optional
`ROW FORMAT`, `STORED AS|BY`, or `USING provider OPTIONS (...)`.

## Multi-insert

Increment 70 added the `#multiInsertQuery` alternative:

```text
[WITH [RECURSIVE] cte, ...]
FROM relation
INSERT INTO [TABLE] name [PARTITION (...)] [IF NOT EXISTS]
    [(BY NAME) | (column, ...)] fromStatementBody
INSERT INTO ... fromStatementBody
```

The FROM clause, the target name, the partition spec, the column list, and the
branch body reuse the existing rules; `fromStatementBody` is the same select or
transform body the FROM-first query uses. At least one branch is required. An
`INSERT` that follows a FROM relation is never read as an implicit relation
alias, and an `INSERT` that follows a select item is never read as an implicit
column alias, when `INTO` follows; an explicit `AS insert` stays a legal alias.

`SqlMultiInsert` carries the CTE prefix, the shared `SqlFrom`, and the ordered
`SqlMultiInsertBranch` entries (target, optional partition, column list, and
`SqlFromStatementBody`). It is a `SqlQueryBody` on `SqlParsed.ast` rather than
a `SqlDml`: the splitter classes the statement with the WITH statements, and
the L0 invariant requires a query body for that class. `SqlParsed.dml` stays
null for the multi-insert, and `EXPLAIN` wraps the query.

Both multi-insert false rejects parse: the labelled `WITH s AS (...)` statement
in `cte-command.sql:9` and the `WITH RECURSIVE r(level)` statement in
`cte-recursion.sql:52`, each with two branches. WITH true accepts move 266 ->
268 and false rejects 2 -> 0, so WITH parity is 100.00%. Overall true accepts
move 16,160 -> 16,162 and false rejects 112 -> 110; overall parity moves 99.32%
-> 99.33%. False accepts remain 0. `INSERT OVERWRITE` inside a branch is
outside this increment.

## DELETE, UPDATE, and MERGE

Increment 67 finished the DML class with the three pinned mutation
alternatives:

```text
DELETE FROM name tableAlias? whereClause?
UPDATE name tableAlias? SET assignmentList whereClause?
MERGE INTO target=name targetAlias=tableAlias
    USING (source=name | (query)) sourceAlias=tableAlias
    ON condition
    (WHEN MATCHED [AND condition] THEN
        DELETE | UPDATE SET * | UPDATE SET assignmentList)*
    (WHEN NOT MATCHED [AND condition] THEN
        INSERT * | INSERT (col, ...) VALUES (expr, ...))*
```

The name is the identifier-lite or multipart name; `WHERE` and `ON` reuse the
expression parser; `tableAlias` is the same rule the query relations use. The
`UPDATE` target uses that rule with `SET` added to the implicit-alias stop
words, because `SET` is a `nonReserved` word and would otherwise be read as the
alias. The pinned rule puts all `WHEN MATCHED` clauses before all
`WHEN NOT MATCHED` clauses; the grammar keeps that order.

The AST adds `SqlDelete` (target, alias, `WHERE`), `SqlUpdate` (target,
assignments, alias, `WHERE`), `SqlMerge` (target, target alias, source, source
alias, `ON` condition, actions), `SqlMergeTableSource` / `SqlMergeQuerySource`,
and the actions `SqlMergeDelete`, `SqlMergeUpdateStar`, `SqlMergeUpdateSet`,
`SqlMergeInsertStar`, and `SqlMergeInsertValues`. Each action carries the
optional `AND` condition. The `SET` assignment reuses the existing
`SqlAssignment` (`name = expression`), the same shape the pipe `|> SET` uses.
All three are `SqlDml` subclasses on `SqlParsed.dml`; `ast`, `ddl`, and
`metadata` stay null, and `EXPLAIN` wraps them.

All 3 DML false rejects parse: 1 `DELETE FROM IDENTIFIER(...) WHERE ...`, 1
`UPDATE IDENTIFIER(...) SET ...`, and 1 `MERGE INTO ... USING ... ON ...
WHEN MATCHED THEN UPDATE SET ...`. There are no Spark-rejected DML statements
in the labelled corpus. DML true accepts move 866 -> 869 and false rejects
3 -> 0, so DML parity is 100.00%. Overall true accepts move 16,151 -> 16,154
and false rejects 121 -> 118; overall parity moves 99.27% -> 99.29%.

Increment 80 added `WHEN NOT MATCHED BY SOURCE [AND condition] THEN DELETE |
UPDATE SET ...`, lowered to `SqlMergeDeleteBySource` and
`SqlMergeUpdateSetBySource`; the matched and not-matched clauses keep their
order and ASTs. Out of this increment: `MERGE WITH SCHEMA EVOLUTION` and the
`WITH` prefix on a non-insert DML statement, which the pinned `ctes?` allows,
and `WHEN NOT MATCHED BY TARGET`. The corpus has no labelled statement for
any of them.

## Metadata statements

Increment 57 added the `DESCRIBE`/`DESC` and `SHOW` family:

```text
DESCRIBE | DESC [TABLE] [EXTENDED | FORMATTED] name [PARTITION (...)]
                     [column] [AS JSON]
DESCRIBE | DESC [QUERY] query
DESCRIBE | DESC FUNCTION [EXTENDED] describeFuncName
DESCRIBE | DESC (SCHEMA | DATABASE | NAMESPACE) [EXTENDED] name
SHOW TABLES [IN | FROM name] [LIKE? 'pattern']
SHOW TABLE EXTENDED [IN | FROM name] LIKE 'pattern' [PARTITION (...)]
SHOW TBLPROPERTIES name [(key)]
SHOW COLUMNS (FROM | IN) name [IN | FROM name]
SHOW VIEWS [IN | FROM name] [LIKE? 'pattern']
SHOW CREATE TABLE name [AS SERDE]
SHOW CURRENT (SCHEMA | DATABASE | NAMESPACE)
SHOW (NAMESPACES | DATABASES | SCHEMAS) [(FROM | IN) name] [LIKE? 'pattern']
SHOW PARTITIONS name [PARTITION (...)]
```

The name reuses the DDL identifier-lite or multipart name rule; `PARTITION`
reuses the DDL partition spec; `DESCRIBE ... query` reuses the query grammar.
`describeFuncName` accepts an identifier reference, a string literal, or an
operator. `SqlDescribe` carries the command, the `TABLE`/`EXTENDED`/`FORMATTED`
flags, the name or query, the partition spec, the optional column, and
`AS JSON`; `SqlShow` carries the kind, the table name, the namespace, the
pattern, the partition spec, the `TBLPROPERTIES` key, and `AS SERDE`. Both are
`SqlMetadata` subclasses on `SqlParsed.metadata`; `ast`, `ddl`, and `dml` stay
null.

Two parse-time checks mirror Spark's `AstBuilder`: `AS JSON` requires
`EXTENDED` and rejects a column name, and a describe partition key without a
value rejects. Both forms are labelled rejects in `describe.sql`, so accepting
them would be a false accept. The relation name rule refuses `SELECT`, `WITH`,
`VALUES`, and `FROM` so the query alternative takes those statements.

All 154 `DESC`-prefixed other-class statements parse, and all 166
describe-class statements parse. The final 5 forms were added in increment 65
with `SqlDescribeNamespace` (`describeNamespace`), `SqlShowCurrentNamespace`
(`showCurrentNamespace`), and `SqlShowPartitions` (`showPartitions`). The
namespace word is carried uppercased as written (`SCHEMA`, `DATABASE`, or
`NAMESPACE`); the `describeNamespace` form puts `EXTENDED` after the namespace
word, matching the pinned rule. Increment 80 added the pinned `namespaces`
rule through `SHOW DATABASES`, `SHOW SCHEMAS`, and `SHOW NAMESPACES`, with the
optional `FROM|IN` namespace and `LIKE?` pattern, as
`SqlShowKind.databases|schemas|namespaces`. The DESCRIBE class is complete at
166 true accepts and 7 true rejects, a parity of 100.00%.

The increment-57 forms moved describe true accepts 0 -> 161 and false rejects
166 -> 5, and other true accepts 24 -> 178 and false rejects 461 -> 307.
Overall true accepts moved 15,366 -> 15,681 and false rejects 906 -> 591;
overall parity moved 94.52% -> 96.43%. Increment 65 moved describe true accepts
161 -> 166 and false rejects 5 -> 0; overall true accepts 16,142 -> 16,147 and
false rejects 130 -> 125; overall parity 99.21% -> 99.24%. False accepts remain
0.

## SET statements

Increment 58 added the `SET` family:

```text
SET
SET -v
SET key[=value]
SET VARIABLE | VAR name = expression [, name = expression]*
SET VARIABLE | VAR (name, ...) = (query)
SET PATH = (DEFAULT_PATH | SYSTEM_PATH | PATH | CURRENT_DATABASE
            | CURRENT_SCHEMA | catalog.schema), ...
SET TIME ZONE ('zone' | LOCAL | INTERVAL ...)
SET "configKey" [= `configValue`]
RESET "configKey"
```

The `SET key[=value]` body is the pinned grammar's `SET .*?` escape hatch, so
it is consumed as one raw span and then checked with Spark's
`visitSetConfiguration` patterns: a key of `[A-Za-z0-9_.:]`, an optional `=`
and an opaque value, or `-v`, or an empty body. `SET VARIABLE` reuses the
expression and query parsers; the row form takes a parenthesized query. `SET
PATH` reuses the multipart name, and a plain element must have a catalog and a
schema. `SET TIME ZONE` accepts a string, `LOCAL`, or an interval; the interval
must have no month or day component, no sub-second component, and an offset
within ±18 hours, matching `visitSetTimeZone`.

Increment 82 added the pinned quoted configuration forms: `SET "key"` and
`SET "key" = `value`` use the `quotedIdentifier` `configKey` and the
`backQuotedIdentifier` `configValue` rules, and `RESET "key"` accepts the same
quoted key. `SET ROLE ...` is the pinned failure alternative and rejects.

`SqlSet` carries the kind (`config`, `variable`, `path`, `timeZone`), the
configuration key and value, the `all` and `verbose` flags, the variable
assignments, the row targets and query, the path elements, and the written time
zone. It is a `SqlMetadata` subclass on `SqlParsed.metadata`; `ast`, `ddl`, and
`dml` stay null.

All 273 SET false rejects parse and the 8 Spark rejects stay rejected. The 8
are `SET PATH = my_schema_no_catalog` (`sql-path.sql:34`), `SET VARIABLE () =
(SELECT 1)` (`sql-session-variables.sql:175`), and six `SET TIME ZONE` forms
(`timezone.sql:6`, `:8`, `:9`, `:10`, `:11`, `:12`). SET true accepts move
0 -> 273 and false rejects 273 -> 0; SET parity is 100.00%. Overall true accepts
move 15,681 -> 15,954 and false rejects 591 -> 318; overall parity moves
96.43% -> 98.08%. False accepts remain 0.

## Final statement remainder and pipelines

Increment 82 added the remaining pinned `statement` alternatives that the
subset grammars did not model with a dedicated AST. They parse as
`SqlSyn.extraStatement` and lower to `SqlExtraStatement(kind)`, where `kind`
is the leading keyword sequence:

```text
SET CATALOG name
ANALYZE TABLES [(FROM | IN) name] COMPUTE STATISTICS [simpleIdentifier]
ALTER TABLE name [PARTITION (...)] REPLACE COLUMNS (qualifiedColType, ...)
ALTER TABLE name DROP [IF EXISTS] PARTITION (...), ... [PURGE]
ALTER TABLE name RECOVER PARTITIONS
ALTER TABLE name (CLUSTER BY (name, ...) | CLUSTER BY NONE)
ALTER TABLE name DEFAULT COLLATION name
ALTER TABLE name ADD tableConstraintDefinition
ALTER TABLE name DROP CONSTRAINT [IF EXISTS] name [RESTRICT | CASCADE]
CREATE [OR REPLACE] VIEW [IF NOT EXISTS] name ... AS codeLiteral
DECLARE name [ASENSITIVE | INSENSITIVE] CURSOR FOR query [FOR READ ONLY]
OPEN name [USING (...)]
FETCH [NEXT FROM | FROM] name INTO name, ...
CLOSE name
SHOW [simpleIdentifier]? FUNCTIONS ... | SHOW PROCEDURES ... |
  SHOW CATALOGS [...] | SHOW COLLATIONS [...]
DESCRIBE | DESC PROCEDURE name
LOAD DATA [LOCAL] INPATH '...' [OVERWRITE] INTO TABLE name [PARTITION (...)]
ADD | LIST simpleIdentifier <rest>
DROP INDEX [IF EXISTS] name ON [TABLE] name
CALL name (arguments)
```

The pipeline forms are `CREATE MATERIALIZED VIEW name ...`,
`CREATE STREAMING TABLE name ...`, and
`CREATE FLOW name [COMMENT '...'] AS INSERT INTO ... query`, with the header
rules `materializedView`, `streamingTable`, `createPipelineDatasetHeader`, and
`createPipelineFlowHeader`. They reuse the table-element list, the free-order
`createTableClauses`, the query grammar, and the DML insert statement.

`unsupportedHiveNativeCommands` implements the 44 pinned Hive command heads
(`CREATE ROLE`, `LOCK TABLE`, `SHOW ROLES`, `DFS`, the `ALTER TABLE ...` Hive
variants, and the rest). The `failNativeCommand` alternative matches a head and
then fails, so those statements are rejected exactly like Spark's
`#failNativeCommand`; the table, view, and index alternatives are tried first
so `CREATE INDEX`, `DROP INDEX`, and `SHOW CREATE TABLE` keep their real
parsers. The `NAMESPACE` spelling is accepted for `CREATE`, `ALTER`, and `DROP`
alongside `SCHEMA` and `DATABASE`.

The 26 unclassed compound/scripting rules (`compoundOrSingleStatement`,
`beginEndCompoundBlock`, `whileStatement`, `ifElseStatement`, and the rest)
remain outside the gated statement subset; the parser's `statement` rule does
not include them.

## DECLARE statements

Increment 59 added the `DECLARE` variable family:

```text
DECLARE [OR REPLACE] [VARIABLE | VAR] name [, name ...] [dataType]
        [(DEFAULT | =) expression]
```

The name reuses the DDL identifier-lite or multipart name rule, the type reuses
the `dataType` rule, and the initializer reuses the expression grammar. The
type is optional only when an initializer is written; a parse-time check
rejects `DECLARE name` with no type and no initializer, matching Spark's
`VARIABLE_TYPE_OR_DEFAULT_REQUIRED`. `DECLARE VARIABLE IF NOT EXISTS ...` is
rejected because `IF` is read as the name and `NOT` as the type, leaving
`EXISTS` as trailing input; the pinned grammar has no `IF NOT EXISTS` clause.
The cursor alternatives are implemented in the final statement grammar:
`DECLARE name [ASENSITIVE|INSENSITIVE] CURSOR FOR query [FOR READ ONLY]`,
`OPEN name [USING (...)]`, `FETCH [NEXT FROM|FROM] name INTO targets`, and
`CLOSE name`. The handler alternative stays out.

`SqlDeclare` carries `orReplace`, the `VARIABLE`/`VAR` flag, the declared
names, the optional type, and the optional initializer. It is a `SqlMetadata`
subclass on `SqlParsed.metadata`; `ast`, `ddl`, and `dml` stay null.

All 79 DECLARE false rejects parse: 58 with `VARIABLE`/`VAR`, 51 with
`OR REPLACE`, 9 with a comma name list, 38 with a `DEFAULT` initializer, and 14
with `=`. The 2 Spark rejects stay rejected: `DECLARE VARIABLE IF NOT EXISTS
var1 INT` (`sql-session-variables.sql:17`) and `DECLARE var1`
(`sql-session-variables.sql:95`). Other true accepts move 178 -> 257 and false
rejects 307 -> 228; overall true accepts move 15,954 -> 16,033 and false rejects
318 -> 239; overall parity moves 98.08% -> 98.56%. False accepts remain 0.

## USE statements

Increment 60 added the `USE` family:

```text
USE [NAMESPACE | DATABASE | SCHEMA] name
```

The name reuses the DDL identifier-lite or multipart name rule. The namespace
word is consumed only when a name follows, so `USE schema` names a database
called `schema`. A name part that is not backticked or an `IDENTIFIER('...')`
literal must match Spark's ANSI unquoted-identifier rule (`[A-Za-z_][A-Za-z0-9_]*`);
this keeps the parser-suite rejects `USE Ɩpfel` and `USE 表1` rejected. A
double-quoted namespace name is a string literal in the default keyword mode, not
an identifier, so `USE SCHEMA "not_exist"` stays rejected by default; it accepts
when `double_quoted_identifiers` is true. The pinned grammar has
no `USE CATALOG` form.

`SqlUse` carries the written namespace kind (`none`, `schema`, `database`,
`namespace`) and the name. It is a `SqlMetadata` subclass on
`SqlParsed.metadata`; `ast`, `ddl`, and `dml` stay null.

All 46 USE false rejects parse: 41 plain `USE name` (9 of them dotted
catalog-schema names) and 5 `USE SCHEMA name` forms; two names use
`IDENTIFIER('...')`. The 1 Spark reject,
`USE SCHEMA "not_exist"` (`double-quoted-identifiers.sql:1`), stays rejected.
Other true accepts move 257 -> 303 and false rejects 228 -> 182; overall true
accepts move 16,033 -> 16,079 and false rejects 239 -> 193; overall parity moves
98.56% -> 98.83%. False accepts remain 0.

## EXPLAIN statements

Increment 61 added `EXPLAIN`:

```text
EXPLAIN [LOGICAL | FORMATTED | EXTENDED | CODEGEN | COST] statement
```

The wrapped statement reuses the normal statement parser, which also allows a
nested `EXPLAIN`. `EXPLAIN` only wraps the parsed statement; it does not
execute it. `SqlExplain` carries the mode (`simple`, `logical`, `formatted`,
`extended`, `codegen`, `cost`) and the inner statement node. The inner node is
a `SqlParsedStatement`, the marker the query, DDL, DML, and metadata families
implement. `SqlExplain` is a `SqlMetadata` subclass on `SqlParsed.metadata`;
`ast`, `ddl`, and `dml` stay null for the outer statement.

All 30 EXPLAIN false rejects parse. The modes are 15 `FORMATTED`, 10 bare,
4 `EXTENDED`, and 1 `COST`; `LOGICAL` and `CODEGEN` are unit-tested but have no
pinned corpus statement. The inner statements are 20 queries, 8
`DESCRIBE`/`DESC` metadata, 1 `CREATE VIEW`, and 1 `INSERT`. There are no
Spark-rejected EXPLAIN statements in the labelled corpus. Other true accepts
move 303 -> 333 and false rejects 182 -> 152; overall true accepts move
16,079 -> 16,109 and false rejects 193 -> 163; overall parity moves 98.83% ->
99.01%. False accepts remain 0.

## TRUNCATE statements

Increment 62 added `TRUNCATE TABLE`:

```text
TRUNCATE TABLE name [PARTITION (...)]
```

The name reuses the DDL identifier-lite or multipart name rule and the
partition spec reuses the DDL rule. `TABLE` and the name are required. The
pinned grammar has no `TRUNCATE` form without `TABLE`.

`SqlTruncate` carries the name and the optional partition spec. It is a
`SqlMetadata` subclass on `SqlParsed.metadata`; `ast`, `ddl`, and `dml` stay
null.

All 16 TRUNCATE false rejects parse: 15 plain `TRUNCATE TABLE name` and 1
`TRUNCATE TABLE IDENTIFIER('ta' || 'b')`; none has a partition spec in the
pinned corpus (the partition form is unit-tested). There are no Spark-rejected
TRUNCATE statements in the labelled corpus. Other true accepts move 333 -> 349
and false rejects 152 -> 136; overall true accepts move 16,109 -> 16,125 and
false rejects 163 -> 147; overall parity moves 99.01% -> 99.11%. False accepts
remain 0.

## RESET statements

Increment 63 added `RESET`:

```text
RESET [key]
```

The key uses the same `[A-Za-z0-9_.:]` pattern as the `SET` configuration key,
and a bare `RESET` clears all overrides. The body after `RESET` is consumed as
one raw span, matching the pinned `RESET .*?` alternative. `SqlReset` carries
the key, or null for a bare `RESET`, on `SqlParsed.metadata`; `ast`, `ddl`, and
`dml` stay null.

All 10 RESET false rejects parse, each a dotted key. There are no
Spark-rejected RESET statements in the labelled corpus. Other true accepts move
349 -> 359 and false rejects 136 -> 126; overall true accepts move 16,125 ->
16,135 and false rejects 147 -> 137; overall parity moves 99.11% -> 99.17%.
False accepts remain 0.

## REFRESH statements

Increment 68 added `REFRESH`:

```text
REFRESH TABLE identifierReference
REFRESH FUNCTION identifierReference
REFRESH (stringLit | .*?)
```

The table and function names use the identifier-lite or multipart name rule.
The resource form is the remainder of the statement, consumed as one raw span
up to the terminator, matching the pinned `.*?`; the AST stores it trimmed and
as written, so a string literal keeps its quotes. Because the third alternative
matches any remainder, `REFRESH TABLE` and `REFRESH FUNCTION` with no name are
resources (`TABLE`, `FUNCTION`), and a bare `REFRESH` is an empty resource.
`REFRESH TABLE t x` leaves trailing input and is not a `Success`, which matches
the parse error Spark reports for the named form.

`SqlRefresh` carries the kind (`table`, `function`, `resource`), the name for a
table or function, and the raw resource text for a resource. It is a
`SqlMetadata` subclass on `SqlParsed.metadata`; `ast`, `ddl`, and `dml` stay
null, and `EXPLAIN` wraps it.

All 3 REFRESH false rejects parse: 2 `REFRESH TABLE` and 1 `REFRESH FUNCTION`,
all with identifier-lite names. There are no Spark-rejected REFRESH statements
in the labelled corpus, and no labelled statement uses the resource form; the
resource form has unit coverage only. Other true accepts move 370 -> 373 and
false rejects 115 -> 112; overall true accepts move 16,154 -> 16,157 and false
rejects 118 -> 115; overall parity moves 99.29% -> 99.30%. False accepts remain
0.

## CACHE and UNCACHE statements

Increment 69 added the cache commands:

```text
CACHE TABLE name [OPTIONS (key value, ...)] [(AS)? query]
UNCACHE TABLE [IF EXISTS] name
CLEAR CACHE
```

The table name uses the identifier-lite or multipart name rule; `OPTIONS`
reuses the DDL property list; the query reuses the query grammar, and `AS` is
optional, so `CACHE TABLE t SELECT 1` and `CACHE TABLE t AS SELECT 1` both
parse. The pinned `LAZY?` modifier is outside this increment: `CACHE LAZY
TABLE t` rejects. The pinned `#clearCache` alternative is implemented because
`CLEAR CACHE` is a complete statement on its own.

`SqlCache` carries the table name, the `OPTIONS` entries (the same
`SqlSerdeProperty` shape the DDL `OPTIONS` clauses use), and the optional query.
`SqlUncache` carries the name and the `IF EXISTS` flag. `SqlClearCache` has no
fields. All three are `SqlMetadata` subclasses on `SqlParsed.metadata`; `ast`,
`ddl`, and `dml` stay null, and `EXPLAIN` wraps them.

All 3 CACHE/UNCACHE false rejects parse: 2 `CACHE TABLE` (1 with an `AS`
query) and 1 `UNCACHE TABLE`, all with identifier-lite names. There are no
Spark-rejected CACHE/UNCACHE statements in the labelled corpus. Other true
accepts move 373 -> 376 and false rejects 112 -> 109; overall true accepts move
16,157 -> 16,160 and false rejects 115 -> 112; overall parity moves 99.30% ->
99.32%. False accepts remain 0.

## REPAIR statements

Increment 71 added the pinned repair alternative:

```text
[MSCK] REPAIR TABLE name [(ADD | DROP | SYNC) PARTITIONS]
```

The pinned rule has no `PARTITION (...)` spec; the shape in the increment
charter with `PARTITION (...)` is not in the grammar, so it rejects.
`ALTER TABLE identifierReference RECOVER PARTITIONS`, the other pinned
recovery alternative, is outside this increment. The table name reuses the
identifier-lite or multipart name rule.

`SqlRepair` carries the name, the `MSCK` flag, and the optional `ADD`, `DROP`,
or `SYNC` action. It is a `SqlMetadata` subclass on `SqlParsed.metadata`;
`ast`, `ddl`, and `dml` stay null, and `EXPLAIN` wraps it.

Increment 71: all 3 remaining other-class false rejects parse: `MSCK REPAIR
TABLE char_part`, `REPAIR TABLE IDENTIFIER('ta' || 'b')`, and `REPLACE TABLE
IDENTIFIER('identifier_clauses.' || 'tab')(c1 INT) USING CSV`. There are no
Spark-rejected statements for these forms in the labelled corpus. Other true
accepts moved 376 -> 379 and false rejects 109 -> 106; overall true accepts
moved 16,162 -> 16,165 and false rejects 110 -> 107; overall parity moved
99.33% -> 99.35%. False accepts remained 0. Increment 72 closes the other
class; see [EXECUTE IMMEDIATE](#execute-immediate).

## EXECUTE IMMEDIATE

Increment 72 added the pinned `#visitExecuteImmediate` alternative:

```text
EXECUTE IMMEDIATE expression [INTO name, ...]
    [USING (argument, ...) | USING argument, ...]
```

The query string is the shared `expression` rule. `INTO` is a comma-separated
multipart-identifier list; `INTO (a, b)` does not parse because the pinned
`multipartIdentifierList` has no parenthesized form. `USING` reuses
`namedExpressionParser`, so each argument is an expression with an optional
alias; both the parenthesized and the bare spelling parse. A repeated non-null
alias rejects at parse time with a located error, matching Spark's
`EXEC_IMMEDIATE_DUPLICATE_ARGUMENT_ALIASES`. Mixed named and positional
arguments stay accepted because Spark rejects those in analysis, which is an
accept label.

`SqlExecuteImmediate` carries the query expression, the `INTO` names, and the
`USING` arguments as `SqlExecuteImmediateArgument(expression, alias?)`. It is
a `SqlMetadata` subclass on `SqlParsed.metadata`; `ast`, `ddl`, and `dml` stay
null, and `EXPLAIN` wraps it.

The two outer rejections in the labelled corpus are
`EXECUTE IMMEDIATE ... INTO (a, b) USING 10` at `execute-immediate.sql:61` and
`EXECUTE IMMEDIATE ... USING 10 as first, 20 as first` at
`execute-immediate.sql:65`. Both remain rejected with a located error. All 106
accept-labelled `EXECUTE IMMEDIATE` statements parse: other true accepts move
379 -> 485 and false rejects 106 -> 0, so other parity is 100.00%. Nine
reject-labelled blocks are excluded as inner-execution outcomes and one Hive
template is excluded; see [Measurement exclusions](#measurement-exclusions).

## ANALYZE statements

Increment 64 added `ANALYZE TABLE`:

```text
ANALYZE TABLE name [PARTITION (...)] COMPUTE STATISTICS
    [NOSCAN | FOR COLUMNS col, ... | FOR ALL COLUMNS]
```

The name reuses the DDL identifier-lite or multipart name rule and the
partition spec reuses the DDL rule, including the dynamic-key form
`PARTITION (ds, hr)`. The statistics scope is plain, `NOSCAN`, `FOR COLUMNS`,
or `FOR ALL COLUMNS`. Spark's builder accepts only `NOSCAN` in the
`simpleIdentifier` slot; any other word there rejects. Increment 82 added
`ANALYZE TABLES [(FROM|IN) name] COMPUTE STATISTICS [simpleIdentifier]` in the
extra statement grammar.

`SqlAnalyze` carries the name, the optional partition spec, the scope, the
`FOR COLUMNS` name list, and the `NOSCAN` flag. It is a `SqlMetadata` subclass
on `SqlParsed.metadata`; `ast`, `ddl`, and `dml` stay null.

All 7 ANALYZE false rejects parse: 3 partition forms (1 with a dynamic-key
list), 2 `FOR ALL COLUMNS`, and 2 identifier-lite names. There are no
Spark-rejected ANALYZE statements in the labelled corpus. Other true accepts
move 359 -> 366 and false rejects 126 -> 119; overall true accepts move 16,135
-> 16,142 and false rejects 137 -> 130; overall parity moves 99.17% -> 99.21%.
False accepts remain 0.

## COMMENT ON statements

Increment 66 added `COMMENT ON`:

```text
COMMENT ON TABLE name IS comment
COMMENT ON (NAMESPACE | DATABASE | SCHEMA) name IS comment
```

`comment` is a string literal or `NULL`, matching the pinned `comment` rule.
The name reuses the DDL identifier-lite or multipart name rule. The pinned
grammar has no `COMMENT ON VIEW` or `COMMENT ON COLUMN` form; those stay
rejected.

`SqlComment` carries the object kind (`table`, `schema`, `database`,
`namespace`), the name, and the decoded comment (null for `IS NULL`). It is a
`SqlMetadata` subclass on `SqlParsed.metadata`; `ast`, `ddl`, and `dml` stay
null.

All 4 COMMENT false rejects parse: 3 `COMMENT ON TABLE` (one with a dotted
string-literal name) and 1 `COMMENT ON SCHEMA`; all use identifier-lite names.
There are no Spark-rejected COMMENT statements in the labelled corpus. Other
true accepts move 366 -> 370 and false rejects 119 -> 115; overall true accepts
move 16,147 -> 16,151 and false rejects 125 -> 121; overall parity moves 99.24%
-> 99.27%. False accepts remain 0.

## False rejects

The parser rejects none of the 16,271 labelled accepts: 0 SELECT, 0 WITH, 0
DDL, 0 DML, 0 SET, 0 DESCRIBE, and 0 other. DDL, DML, SET, `DESCRIBE`/`SHOW`,
the DECLARE variable family, USE, EXPLAIN, TRUNCATE, RESET, REFRESH, CACHE,
UNCACHE, CLEAR CACHE, REPAIR, `EXECUTE IMMEDIATE`, ANALYZE, the metadata
family, and every WITH and SELECT statement in the labelled corpus are
complete.

The ten statements that are not labels are measurement exclusions, not false
rejects: the nine inner-execution `EXECUTE IMMEDIATE` blocks and the Hive
template listed under [Measurement exclusions](#measurement-exclusions). The
first-cause table for the labelled corpus is empty:

| Cause | Statements | Sample |
|---|---:|---|
| total | 0 | |

A statement can carry several gaps; the causes are the first partial cause from
`tool/partial_reason.dart` or the first failure keyword, so the increments
overlap. The `TRANSFORM ... USING` body, the FROM-first main
query, and the four dynamic `IDENTIFIER(...)` forms now parse, so six
statements left this list. `transform`, `join`, `lateral view`, and
`tablesample` are 0 as first causes. Inline-table names and aliased rows also
parse, so `inline table` is 0, `QUALIFY` is 0, `identifier d` is 0,
`adjacent strings` is 0, `unclosed selectItem` is 0, `udf` is 0,
`symbol .` is 0, `subquery` is 0, `predicate` is 0, and the five singleton
causes `parenthesized`, `function identifier`, `identifier by`,
`identifier window`, and `function select` are 0. `symbol $` is 1:
`identifier-clause.sql:1` is a Hive variable template that Spark substitutes
before parsing; it is a measurement exclusion, not a false reject. The
`fromClause`, `literal`, `identifier placing`, `struct`,
`case`, `nulls ordering`, `shift`, `identifier partition`, `interval`, `array`,
`identifier as`, `identifier offset`, `try_cast`, and `nearest` causes are 0:
the special string forms, `STRUCT(...)` constructor, simple `CASE`,
`IGNORE`/`RESPECT NULLS` suffix, shift operators, table-function arguments,
single-string intervals, generator multi-alias, query-level and pipe `OFFSET`,
`TRY_CAST`, and `NEAREST BY` statements in the corpus parse. `symbol :`,
`EXTRACT`, `typed literal`,
`subscript`, and the semi-structured path are 0 as first causes. Window frames,
windows, `FILTER`, `WITHIN GROUP`, hex/binary literals, grouping sets,
`COLLATE`, star `EXCEPT`, pipe operators, named arguments, subscripts, `PIVOT`,
`UNPIVOT`, the row constructor, the predicate rule, the transform clause, and
table sampling are 0 as first causes.

The false-reject list in `conformance/out/oracle.json` is empty and every
per-statement label is in `conformance/out/oracle-statements.jsonl`.

## Parser suites

`test/parser_suite_test.dart` transcribes the reject cases from the pinned
parser suites. A case is a `parseException(...)` call with a literal argument.
`ExpressionParserSuite` fragments are wrapped in `SELECT` because that suite
parses expressions, not statements.

| Measure | Count |
|---|---:|
| Transcribed | 84 |
| Runnable | 79 |
| Skipped | 5 |
| Rejected by `parseSql` | 79 |
| Known false accepts | 0 |
| Unexpected accepts | 0 |

The 5 skipped cases are table-schema fragments (`a`, `a INT b long`, and three
similar strings from `TableSchemaParserSuite`). They are not SQL statements, so
running them through `parseSql` would test the statement entry point rather than
the schema grammar.

All 17 previously recorded false accepts now reject. The four type accepts
(`badtype`, `CHAR`, `Varchar`, `Character`) are fixed by the type-name
validation; the other 13 are fixed by the typed-literal, numeric, and interval
validation. The test no longer carries a `knownFalseAccept` flag.

Cases whose SQL is computed in the suite (`parseException(sql)`
where `sql` is a `val`, a string interpolation, or a plan-equality assertion) are
not transcribed. `PlanParserSuite` is excluded because its reject assertions
accompany plan-equality checks. `SqlScriptingParserSuite` is excluded because its
cases are script blocks, not single statements. `PivotParserSuite` and
`UnpivotParserSuite` contain no literal `parseException` cases; their assertions
are plan-equality checks.

## Grammar matrix

The matrix is generated by `tool/grammar_matrix.dart` from the pinned grammar.
The implemented set is a hand audit of `lib/src` against the pinned rules; the
rule and alternative counts are mechanical. `tested` means an implemented rule
whose construct keyword appears in the Dart test suite. `partial` means some
alternatives are handled, or a single alternative is handled only in part
(optional subclauses). `missing` means none are. `out-of-scope` means the rule
is reachable only under a configuration this parser does not model.

`ansiNonReserved` is out of scope: it is reachable only under
`SQL_standard_keyword_behavior=true`, which this parser does not expose because
the 345-alternative ANSI list needs the keyword table the subset does not have.
It is listed in the per-rule table and excluded from the
default-configuration coverage. `nonReserved` is the default keyword list; all
410 alternatives are accepted as identifiers, so it counts as implemented and
tested.

| Parser | Count |
|---|---:|
| Rules | 285 |
| Alternatives (top-level split) | 1,552 |
| Tested | 183 |
| Implemented, untested | 2 |
| Partial | 14 |
| Missing | 85 |
| Out of scope | 1 |

| Class | Rules | Tested | Implemented | Partial | Missing | Coverage |
|---|---:|---:|---:|---:|---:|---:|
| select | 146 | 126 | 1 | 7 | 12 | 86.99% |
| with | 20 | 20 | 0 | 0 | 0 | 100.00% |
| ddl | 200 | 152 | 1 | 9 | 38 | 76.50% |
| dml | 164 | 138 | 1 | 8 | 17 | 84.76% |
| set | 146 | 126 | 1 | 7 | 12 | 86.99% |
| describe | 150 | 129 | 1 | 7 | 13 | 86.67% |
| other | 250 | 175 | 2 | 14 | 59 | 70.80% |
Coverage counts `tested` and `implemented` as covered; `partial`, `missing`, and
`out-of-scope` are not. A rule can belong to several classes, so the class rows
overlap. The select row has 12 missing rules, mostly hints and the expression
forms listed under the false rejects. The DDL row has 38 missing rules; DML 17;
other 59.

Increment 18 implemented the complex type grammar: `dataType` (4 of 4),
`nonTrivialPrimitiveType` (9 of 9), `trivialPrimitiveType` (18 of 18),
`complexColType`, and `complexColTypeList`. Increment 19 moved
`queryOrganization` from partial to tested after adding `OFFSET`, increment
21 moved `literalType` from partial to tested after adding the single-string
`INTERVAL` typed literal, increment 22 moved `namedExpression` from partial to
tested after adding select-item alias lists, and increment 23 moved
`nearestByClause` from missing to tested after adding the nearest join, and
increment 28 moved `shiftOperator` from missing to 3 of 3 tested, and increment
29 moved `functionTableSubqueryArgument`, `tableArgumentPartitioning`, and
`functionTableArgument` to tested, and increment 30 moved `ctes` and
`namedQuery` from missing to tested, and increment 50 moved `resource`,
`defaultExpression`, `colDefinitionList`, `colDefinition`,
`colDefinitionOption` (3 of 5, partial), `routineCharacteristics`,
`routineLanguage`, `specificName`, `deterministic`, `sqlDataAccess`,
`nullCall`, and `rightsClause` to tested or partial, and increment 51 moved
`statement` to 13 implemented alternatives and `alterColumnSpecList`,
`alterColumnSpec`, `alterColumnAction` (4 of 6), `colPosition`,
`partitionSpec`, `partitionSpecLocation`, and `partitionVal` to tested or
partial, and increment 52 moved `statement` to 14 implemented alternatives by
adding the `createNamespace` alternative, and increment 53 moved `statement` to
15 implemented alternatives by adding the `createTempViewUsing` alternative,
and increment 54 moved `statement` to 16 implemented alternatives by adding the
`createTableLike` alternative, and increment 55 extended the timestamp zone and
inline-table alias without moving a matrix count: `inlineTable`, `tableAlias`,
`identifierList`, and `literalType` were already implemented and tested, and
`constant` moved to 8 of 8 tested, and increment 56 moved `statement` to 17
implemented alternatives by adding the `dmlStatementNoWith` alternative,
`insertInto` to 2 of 6 partial, and `dmlStatementNoWith` to 1 of 5 partial;
`OVERWRITE` moved to tested in the lexer, and increment 57 moved `statement` to
26 implemented alternatives by adding the six `SHOW` alternatives and the three
`DESCRIBE` alternatives, and `describeFuncName` (7 of 7) and `describeColName`
(1 of 1) from missing to tested; increment 58 moved `setResetStatement` to 6 of
13 partial and `pathElement` (6 of 6), `timezone` (2 of 2), `assignmentList`
(1 of 1), and `assignment` (1 of 1) to tested; increment 59 moved `statement` to
27 implemented alternatives and `variableDefaultExpression` (1 of 1) to tested;
increment 60 moved `statement` to 29 implemented alternatives and `namespace`
(3 of 3) from partial to tested; increment 61 moved `statement` to 30
implemented alternatives; increment 62 moved `statement` to 31; increment 63
moved `setResetStatement` to 7 of 13 partial; increment 64 moved `statement`
to 32; increment 65 moved `statement` to 35 by adding `describeNamespace`,
`showCurrentNamespace`, and `showPartitions`; increment 66 moved `statement`
to 37 by adding `commentTable` and `commentNamespace`; increment 67 moved
`statement` to 40 and `dmlStatementNoWith` to 4 of 5 by adding
`deleteFromTable`, `updateTable`, and `mergeIntoTable`, and moved `setClause`,
`matchedClause`, `notMatchedClause`, `matchedAction`, and `notMatchedAction`
from missing to tested; increment 68 moved `statement` to 43 implemented
alternatives by adding the `refreshTable`, `refreshFunction`, and
`refreshResource` alternatives; increment 69 moved `statement` to 46
implemented alternatives by adding the `cacheTable`, `uncacheTable`, and
`clearCache` alternatives; increment 70 moved `statement` to 47 implemented
alternatives by adding the `multiInsertQuery` alternative and moved
`dmlStatementNoWith` to 5 of 5 and `multiInsertQueryBody` (1 of 1) to tested;
increment 71 moved `statement` to 49 implemented alternatives by adding the
`replaceTable` and `repairTable` alternatives and moved `replaceTableHeader`
(1 of 1) to tested; increment 72 moved `statement` to 50 by adding the
`executeImmediate` alternative and moved `executeImmediate` (1 of 1) and
`executeImmediateUsing` (2 of 2) to tested; increment 73 moved `relationPrimary`
to 7 of 7 and moved `streamRelationPrimary` (4 of 4), `temporalClause` (2 of
2), `changesClause` (2 of 2), `streamChangesClause` (2 of 2), `watermarkClause`
(1 of 1), `identifiedByClause` (1 of 1), `optionsClause` (1 of 1), `version`
(2 of 2), `tableFunctionCallWithTrailingClauses` (1 of 1), and `exceptClause`
(1 of 1) to tested; increment 75 moved the with class to 20 of 20 by crediting
`query` (1 of 1), `constant` (8 of 8), `strictIdentifier` (5 of 5),
`simpleStrictIdentifier` (4 of 4), `namedParameterMarker` (1 of 1),
`parameterMarker` (2 of 2), `quotedIdentifier` (2 of 2), `integerValue` (2 of
2), and `singleStringLit` (2 of 2); increment 76 credited
`backQuotedIdentifier` (1 of 1).
`FORMATTED` moved to tested in the lexer at increment 57; the `DESCRIBE` and
`SHOW` keyword rules were already tested; increments 58 through 64 moved
`CATALOG`, `DEFAULT_PATH`, `SHORT`, `SYSTEM_PATH`, `CURRENT_DATABASE`, `CURSOR`,
`DECLARE`, `CODEGEN`, `COST`, `EXPLAIN`, `TRUNCATE`, `RESET`, and `STATISTICS`
to tested; increment 68 moved `REFRESH` to tested in the lexer; increment 69
moved `CLEAR`, `UNCACHE`, and `LAZY` to tested; increment 71 moved `MSCK` and
`REPAIR` to tested; increment 72 moved `EXECUTE` and `IMMEDIATE` to tested;
increment 73 moved `DELAY`, `EXCLUSIVE`, `IDENTIFIED`, `INCLUSIVE`, `STREAM`,
`SYSTEM_TIME`, `SYSTEM_VERSION`, and `WATERMARK` to tested; increment 75 moved
`QUESTION` to tested.
`colDefinitionOption` is 5 of 5 after increment 81: `NOT NULL`, `DEFAULT`,
`COMMENT`, `GENERATED ALWAYS AS`, and the identity forms are implemented.
`collationSpec` was already tested by the view and ALTER forms.
The hand
counts: `literalType` is 8 of 8 after
the binary literal, `functionName` is 6 of 6, `strictNonReserved` is 16 of 16,
and `strictIdentifier` is 5 of 5. `primaryExpression` is 30 of 30,
`functionArgument` is 2 of 2, `namedArgumentExpression` is 1 of 1,
`functionTableArgument` is 2 of 2, and `tableFunctionCall` is 1 of 1. The new rules in
increment 14 were `relationExtension`, `pivotClause`, `pivotColumn`,
`pivotValue`, and the eleven `unpivot*` rules; increment 15 completed
`predicate` and `errorCapturingNot`; increment 16 completes the five
semi-structured path rules. Rules with fewer implemented alternatives
than alternatives (`statement`, `constant`, `strictIdentifier`) report partial
instead of tested. Increment 79 credited the seventeen shared six-class rules
that are not hints: `primaryExpression` (30), `queryTerm` (6),
`operatorPipeRightSide` (13), `fromClause`, `selectClause`, `relation`, and
`tableFunctionCall` leave the subclause-partial set, and `unitInMultiUnits`
(20), `unitInUnitToUnit` (6), `errorCapturingMultiUnitsInterval` (1),
`errorCapturingUnitToUnitInterval` (1), `withLocalTimeZone` (1),
`withoutTimeZone` (1), `functionTableNamedArgumentExpression` (1),
`functionTableReferenceArgument` (2), `collateClause` (1), and
`multipartIdentifierList` (1) move from missing to tested. Increment 80 credited the two hint rules and
the dml/describe remainder: `hint` (1), `hintStatement` (2), `insertInto` (6),
`createFileFormat` (2), `fileFormat` (2), `storageHandler` (1),
`notMatchedBySourceClause` (1), `notMatchedBySourceAction` (2), and
`namespaces` (3). The parser status is 209 tested / 2 implemented / 6 partial /
67 missing / 1 out-of-scope. Select, set, dml, describe, and with are 100%;
ddl is 87.50% and other 81.20%, so the gate is 2 FAIL / 33 PASS. Increment 81
credited the DDL constraint, table-element, generation/identity/sequence, and
create-table-clause block, plus the other-class copies: the twelve constraint
rules, `tableElementList`/`tableElement`,
`qualifiedColTypeWithPositionList`/`qualifiedColTypeWithPosition`,
`colDefinitionDescriptorWithPosition`, `colDefinitionOption` (5),
`generationExpression` (2), `identityColSpec`, `sequenceGeneratorOption` (2),
`sequenceGeneratorStartOrStep` (2), `createTableHeader`, `clusterBySpec`,
`skewSpec`, `createTableClauses`, `expressionPropertyList`/`expressionProperty`
(2), `codeLiteral`, `comment` (2), `multipartIdentifierPropertyList`/
`multipartIdentifierProperty` (1 each), `constantList`, `nestedConstantList`,
`transformArgument` (2), `partitionField` (2), `transform` (2), and
`alterColumnAction` (6). Increment 82 credited the last nine other-class rules:
`statement` (92 alternatives), `setResetStatement` (13), `materializedView`,
`streamingTable`, `createPipelineDatasetHeader`, `createPipelineFlowHeader`,
`configKey`, `configValue`, and `unsupportedHiveNativeCommands` (44
alternatives). The 26 unclassed compound/scripting rules stay outside the
gated subset. The parser status is 256 tested / 2 implemented / 0 partial / 26
missing / 1 out-of-scope. Every statement class is 100%, so the gate is 0 FAIL
/ 35 PASS.

### Parser rules

| Rule | Alts | Impl | Status | Classes |
|---|---:|---:|---|---|
| `compoundOrSingleStatement` | 2 | 0 | missing |  |
| `singleCompoundStatement` | 1 | 0 | missing |  |
| `beginEndCompoundBlock` | 1 | 0 | missing |  |
| `compoundBody` | 1 | 0 | missing |  |
| `compoundStatement` | 13 | 0 | missing |  |
| `setStatementInsideSqlScript` | 2 | 0 | missing |  |
| `sqlStateValue` | 1 | 0 | missing |  |
| `declareConditionStatement` | 1 | 0 | missing |  |
| `conditionValue` | 4 | 0 | missing |  |
| `conditionValues` | 1 | 0 | missing |  |
| `declareHandlerStatement` | 1 | 0 | missing |  |
| `whileStatement` | 1 | 0 | missing |  |
| `ifElseStatement` | 1 | 0 | missing |  |
| `repeatStatement` | 1 | 0 | missing |  |
| `leaveStatement` | 1 | 0 | missing |  |
| `iterateStatement` | 1 | 0 | missing |  |
| `caseStatement` | 2 | 0 | missing |  |
| `loopStatement` | 1 | 0 | missing |  |
| `forStatement` | 1 | 0 | missing |  |
| `singleStatement` | 1 | 1 | tested |  |
| `beginLabel` | 1 | 0 | missing |  |
| `endLabel` | 1 | 0 | missing |  |
| `singleExpression` | 1 | 1 | tested |  |
| `singleTableIdentifier` | 1 | 1 | tested |  |
| `singleMultipartIdentifier` | 1 | 1 | tested |  |
| `singleFunctionIdentifier` | 1 | 1 | tested |  |
| `singleDataType` | 1 | 1 | tested |  |
| `singleTableSchema` | 1 | 0 | missing |  |
| `singlePathElementList` | 1 | 0 | missing |  |
| `singleRoutineParamList` | 1 | 0 | missing |  |
| `statement` | 92 | 92 | tested | other |
| `materializedView` | 1 | 1 | tested | other |
| `streamingTable` | 1 | 1 | tested | other |
| `createPipelineDatasetHeader` | 1 | 1 | tested | other |
| `streamRelationPrimary` | 4 | 4 | tested | ddl, describe, dml, other, select, set |
| `setResetStatement` | 13 | 13 | tested | other |
| `pathElement` | 6 | 6 | tested | other |
| `executeImmediate` | 1 | 1 | tested | other |
| `executeImmediateUsing` | 2 | 2 | tested | other |
| `timezone` | 2 | 2 | tested | other |
| `configKey` | 1 | 1 | tested | other |
| `configValue` | 1 | 1 | tested | other |
| `unsupportedHiveNativeCommands` | 44 | 44 | tested | other |
| `createTableHeader` | 1 | 1 | tested | other |
| `replaceTableHeader` | 1 | 1 | tested | other |
| `clusterBySpec` | 1 | 1 | tested | ddl, other |
| `bucketSpec` | 1 | 1 | tested | other |
| `skewSpec` | 1 | 1 | tested | other |
| `locationSpec` | 1 | 1 | tested | ddl, other |
| `schemaBinding` | 1 | 1 | tested | ddl, other |
| `commentSpec` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `singleQuery` | 1 | 1 | tested |  |
| `query` | 1 | 1 | tested | ddl, describe, dml, other, select, set, with |
| `insertInto` | 6 | 6 | tested | dml, other |
| `partitionSpecLocation` | 1 | 1 | tested | ddl, other |
| `partitionSpec` | 1 | 1 | tested | ddl, describe, dml, other |
| `partitionVal` | 2 | 2 | tested | ddl, describe, dml, other |
| `createPipelineFlowHeader` | 1 | 1 | tested | other |
| `namespace` | 3 | 3 | tested | ddl, describe, other |
| `namespaces` | 3 | 3 | tested | describe, other |
| `variable` | 2 | 2 | tested | ddl, other |
| `describeFuncName` | 7 | 7 | tested | other |
| `describeColName` | 1 | 1 | tested | other |
| `ctes` | 1 | 1 | tested | ddl, describe, dml, other, select, set, with |
| `namedQuery` | 1 | 1 | tested | ddl, describe, dml, other, select, set, with |
| `tableProvider` | 1 | 1 | tested | ddl, dml, other |
| `createTableClauses` | 1 | 1 | tested | other |
| `propertyList` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `property` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `propertyKey` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `propertyKeyOrStringLit` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `propertyKeyOrStringLitNoCoalesce` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `propertyValue` | 4 | 4 | tested | ddl, describe, dml, other, select, set |
| `expressionPropertyList` | 1 | 1 | tested | other |
| `expressionProperty` | 2 | 2 | tested | other |
| `constantList` | 1 | 1 | tested | other |
| `nestedConstantList` | 1 | 1 | tested | other |
| `createFileFormat` | 2 | 2 | tested | ddl, dml, other |
| `fileFormat` | 2 | 2 | tested | ddl, dml, other |
| `storageHandler` | 1 | 1 | tested | ddl, dml, other |
| `resource` | 1 | 1 | tested | ddl, other |
| `dmlStatementNoWith` | 5 | 5 | tested | dml, other |
| `identifierReference` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `catalogIdentifierReference` | 3 | 0 | missing |  |
| `queryOrganization` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `multiInsertQueryBody` | 1 | 1 | tested | dml, other |
| `queryTerm` | 6 | 6 | tested | ddl, describe, dml, other, select, set |
| `queryPrimary` | 5 | 5 | tested | ddl, describe, dml, other, select, set |
| `sortItem` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `fromStatement` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `fromStatementBody` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `querySpecification` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `transformClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `selectClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `setClause` | 1 | 1 | tested | dml, other |
| `matchedClause` | 1 | 1 | tested | dml, other |
| `notMatchedClause` | 1 | 1 | tested | dml, other |
| `notMatchedBySourceClause` | 1 | 1 | tested | dml, other |
| `matchedAction` | 3 | 3 | tested | dml, other |
| `notMatchedAction` | 2 | 2 | tested | dml, other |
| `notMatchedBySourceAction` | 2 | 2 | tested | dml, other |
| `exceptClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `assignmentList` | 1 | 1 | tested | dml, other |
| `assignment` | 1 | 1 | tested | dml, other |
| `whereClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `havingClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `qualifyClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `hint` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `hintStatement` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `fromClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `temporalClause` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `changesClause` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `streamChangesClause` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `aggregationClause` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `groupByClause` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `groupingAnalytics` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `groupingElement` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `groupingSet` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `pivotClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `pivotColumn` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `pivotValue` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotNullClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotOperator` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotSingleValueColumnClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotMultiValueColumnClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotColumnSet` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotValueColumn` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotNameColumn` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotColumnAndAlias` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotColumn` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unpivotAlias` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `lateralView` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `watermarkClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `setQuantifier` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `relation` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `relationExtension` | 3 | 3 | tested | ddl, describe, dml, other, select, set |
| `joinRelation` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `joinType` | 7 | 7 | tested | ddl, describe, dml, other, select, set |
| `joinCriteria` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `nearestByClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `sample` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `sampleMethod` | 4 | 4 | tested | ddl, describe, dml, other, select, set |
| `identifierList` | 1 | 1 | tested | ddl, describe, dml, other, select, set, with |
| `identifierSeq` | 1 | 1 | tested | ddl, describe, dml, other, select, set, with |
| `orderedIdentifierList` | 1 | 1 | tested | other |
| `orderedIdentifier` | 1 | 1 | tested | other |
| `identifierCommentList` | 1 | 1 | tested | ddl, other |
| `identifierComment` | 1 | 1 | tested | ddl, other |
| `relationPrimary` | 7 | 7 | tested | ddl, describe, dml, other, select, set |
| `optionsClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `identifiedByClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `inlineTable` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `functionTableSubqueryArgument` | 3 | 3 | tested | ddl, describe, dml, other, select, set |
| `tableArgumentPartitioning` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `functionTableNamedArgumentExpression` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `functionTableReferenceArgument` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `functionTableArgument` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `tableFunctionCall` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `tableFunctionCallWithTrailingClauses` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `tableAlias` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `rowFormat` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `multipartIdentifierList` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `multipartIdentifier` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `multipartIdentifierPropertyList` | 1 | 1 | tested | ddl, other |
| `multipartIdentifierProperty` | 1 | 1 | tested | ddl, other |
| `tableIdentifier` | 1 | 1 | tested | ddl, other |
| `functionIdentifier` | 1 | 1 | tested |  |
| `namedExpression` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `namedExpressionSeq` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `partitionFieldList` | 1 | 1 | tested | other |
| `partitionField` | 2 | 2 | tested | other |
| `transform` | 2 | 2 | tested | other |
| `transformArgument` | 2 | 2 | tested | other |
| `expression` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `namedArgumentExpression` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `functionArgument` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `expressionSeq` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `booleanExpression` | 5 | 5 | tested | ddl, describe, dml, other, select, set |
| `predicate` | 9 | 9 | tested | ddl, describe, dml, other, select, set |
| `errorCapturingNot` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `valueExpression` | 9 | 9 | tested | ddl, describe, dml, other, select, set |
| `shiftOperator` | 3 | 3 | tested | ddl, describe, dml, other, select, set |
| `datetimeUnit` | 11 | 11 | tested | ddl, describe, dml, other, select, set |
| `primaryExpression` | 30 | 30 | tested | ddl, describe, dml, other, select, set |
| `semiStructuredExtractionPath` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `jsonPathIdentifier` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `jsonPathBracketedIdentifier` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `jsonPathFirstPart` | 3 | 3 | tested | ddl, describe, dml, other, select, set |
| `jsonPathParts` | 4 | 4 | tested | ddl, describe, dml, other, select, set |
| `literalType` | 8 | 8 | tested | ddl, describe, dml, other, select, set |
| `constant` | 8 | 8 | tested | ddl, describe, dml, other, select, set |
| `namedParameterMarker` | 1 | 1 | tested | ddl, describe, dml, other, select, set, with |
| `comparisonOperator` | 8 | 8 | tested | ddl, describe, dml, other, select, set |
| `arithmeticOperator` | 11 | 11 | tested | other |
| `predicateOperator` | 4 | 4 | implemented | other |
| `booleanValue` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `interval` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `errorCapturingMultiUnitsInterval` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `multiUnitsInterval` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `errorCapturingUnitToUnitInterval` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unitToUnitInterval` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `intervalValue` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `unitInMultiUnits` | 20 | 20 | tested | ddl, describe, dml, other, select, set |
| `unitInUnitToUnit` | 6 | 6 | tested | ddl, describe, dml, other, select, set |
| `colPosition` | 2 | 2 | tested | ddl, other |
| `collationSpec` | 1 | 1 | tested | ddl, other |
| `collateClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `nonTrivialPrimitiveType` | 9 | 9 | tested | ddl, describe, dml, other, select, set |
| `trivialPrimitiveType` | 18 | 18 | tested | ddl, describe, dml, other, select, set |
| `withLocalTimeZone` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `withoutTimeZone` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `primitiveType` | 3 | 3 | tested | ddl, describe, dml, other, select, set |
| `dataType` | 4 | 4 | tested | ddl, describe, dml, other, select, set |
| `qualifiedColTypeWithPositionList` | 1 | 1 | tested | ddl, other |
| `qualifiedColTypeWithPosition` | 1 | 1 | tested | ddl, other |
| `colDefinitionDescriptorWithPosition` | 4 | 4 | tested | ddl, other |
| `defaultExpression` | 1 | 1 | tested | ddl, other |
| `variableDefaultExpression` | 1 | 1 | tested | other |
| `colTypeList` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `colType` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `tableElementList` | 1 | 1 | tested | other |
| `tableElement` | 2 | 2 | tested | other |
| `colDefinitionList` | 1 | 1 | tested | ddl, other |
| `colDefinition` | 1 | 1 | tested | ddl, other |
| `colDefinitionOption` | 5 | 5 | tested | ddl, other |
| `generationExpression` | 2 | 2 | tested | ddl, other |
| `identityColSpec` | 1 | 1 | tested | ddl, other |
| `sequenceGeneratorOption` | 2 | 2 | tested | ddl, other |
| `sequenceGeneratorStartOrStep` | 2 | 2 | tested | ddl, other |
| `complexColTypeList` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `complexColType` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `codeLiteral` | 1 | 1 | tested | ddl, other |
| `routineCharacteristics` | 1 | 1 | tested | ddl, other |
| `routineLanguage` | 1 | 1 | tested | ddl, other |
| `specificName` | 1 | 1 | tested | ddl, other |
| `deterministic` | 2 | 2 | tested | ddl, other |
| `sqlDataAccess` | 4 | 4 | tested | ddl, other |
| `nullCall` | 2 | 2 | tested | ddl, other |
| `rightsClause` | 2 | 2 | tested | ddl, other |
| `whenClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `windowClause` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `namedWindow` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `windowSpec` | 3 | 3 | tested | ddl, describe, dml, other, select, set |
| `windowFrame` | 4 | 4 | tested | ddl, describe, dml, other, select, set |
| `frameBound` | 3 | 3 | tested | ddl, describe, dml, other, select, set |
| `qualifiedNameList` | 1 | 0 | missing |  |
| `functionName` | 6 | 6 | tested | ddl, describe, dml, other, select, set |
| `qualifiedName` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `errorCapturingIdentifier` | 1 | 1 | tested | ddl, describe, dml, other, select, set, with |
| `errorCapturingIdentifierExtra` | 2 | 2 | tested | ddl, describe, dml, other, select, set, with |
| `identifier` | 2 | 2 | tested | ddl, describe, dml, other, select, set, with |
| `simpleIdentifier` | 2 | 2 | tested | ddl, describe, dml, other, select, set, with |
| `strictIdentifier` | 5 | 5 | tested | ddl, describe, dml, other, select, set, with |
| `simpleStrictIdentifier` | 4 | 4 | tested | ddl, describe, dml, other, select, set, with |
| `quotedIdentifier` | 2 | 2 | tested | ddl, describe, dml, other, select, set, with |
| `backQuotedIdentifier` | 1 | 1 | tested | other |
| `number` | 10 | 10 | implemented | ddl, describe, dml, other, select, set |
| `integerValue` | 2 | 2 | tested | ddl, describe, dml, other, select, set, with |
| `columnConstraintDefinition` | 1 | 1 | tested | ddl, other |
| `columnConstraint` | 3 | 3 | tested | ddl, other |
| `tableConstraintDefinition` | 1 | 1 | tested | ddl, other |
| `tableConstraint` | 3 | 3 | tested | ddl, other |
| `checkConstraint` | 1 | 1 | tested | ddl, other |
| `uniqueSpec` | 2 | 2 | tested | ddl, other |
| `uniqueConstraint` | 1 | 1 | tested | ddl, other |
| `referenceSpec` | 1 | 1 | tested | ddl, other |
| `foreignKeyConstraint` | 1 | 1 | tested | ddl, other |
| `constraintCharacteristic` | 2 | 2 | tested | ddl, other |
| `enforcedCharacteristic` | 2 | 2 | tested | ddl, other |
| `relyCharacteristic` | 2 | 2 | tested | ddl, other |
| `alterColumnSpecList` | 1 | 1 | tested | ddl, other |
| `alterColumnSpec` | 1 | 1 | tested | ddl, other |
| `alterColumnAction` | 6 | 6 | tested | ddl, other |
| `singleStringLitWithoutMarker` | 2 | 2 | tested | ddl, describe, dml, other, select, set, with |
| `singleStringLit` | 2 | 2 | tested | ddl, describe, dml, other, select, set, with |
| `parameterMarker` | 2 | 2 | tested | ddl, describe, dml, other, select, set, with |
| `stringLit` | 1 | 1 | tested | ddl, describe, dml, other, select, set, with |
| `comment` | 2 | 2 | tested | other |
| `version` | 2 | 2 | tested | ddl, describe, dml, other, select, set |
| `operatorPipeRightSide` | 13 | 13 | tested | ddl, describe, dml, other, select, set |
| `operatorPipeSetAssignmentSeq` | 1 | 1 | tested | ddl, describe, dml, other, select, set |
| `ansiNonReserved` | 345 | 0 | out-of-scope | ddl, describe, dml, other, select, set, with |
| `strictNonReserved` | 16 | 16 | tested | ddl, describe, dml, other, select, set, with |
| `nonReserved` | 410 | 410 | tested | ddl, describe, dml, other, select, set, with |

### Lexer rules

| Lexer | Count |
|---|---:|
| Rules | 488 |
| Non-fragment | 482 |
| Fragments | 6 |
| Tested | 427 |
| Implemented, untested | 53 |
| Partial | 2 |
| Missing | 0 |

The lexer status is per rule, not per token use. Keyword rules are lexable
because the lexer treats a bare word as a keyword only where the parser consumes
it; `tested` means the keyword appears in the test suite. Symbol rules are
implemented when every literal alternative is in `sqlSymbols` in
`lib/src/lexer.dart`. The counts cover the 482 non-fragment rules. `ARROW` and
`FAT_ARROW` were implemented and tested in increment 12, `TRANSFORM` and
`VARIANT` moved to tested then, `LEFT_BRACKET`, `RIGHT_BRACKET`, and `INDEX`
moved in increment 13, and `PIVOT`, `UNPIVOT`, and `SEPARATED` moved in
increment 14, and `BANG`, `HAT`, `INSENSITIVE`, `RLIKE`, and `SOME` moved in
increment 15. In increment 16, `COLON` and `VERSION` moved, and increment 17 moved `DAYS`,
`FIELDS`, `HOURS`, `MILLISECOND`, `MINUTE`, `MINUTES`, and `QUARTER`. In
increment 18, `GEOGRAPHY` and `GEOMETRY` move to tested from the type tests and
`EXTENDED` moves because the word appears in the test source. `QUALIFY` moved
with the extended EXTRACT word test, increment 20 moved `TRY_CAST` from the
cast tests, increment 23 moved `APPROX`, `DETERMINISTIC`, `DISTANCE`,
`NEAREST`, `SIMILARITY`, and `USER` from the nearest-by corpus and tests, and
increment 24 moved `OPTION`, `OPTIONS`, `OVERLAY`, and `PLACING` from the
special-function corpus, and increment 28 moved `SHIFT_LEFT`, `SHIFT_RIGHT`,
and `SHIFT_RIGHT_UNSIGNED` from the shift tests, increment 29 moved `SINGLE`
from the table-argument tests, increment 30 moved `RECURSION` from the CTE
tests, and increment 32 moved `COLLECTION`, `DELIMITED`, `ESCAPED`, `FORMAT`,
`LINES`, `PROPERTIES`, `RECORDREADER`, `RECORDWRITER`, `REDUCE`, `SERDE`,
`SERDEPROPERTIES`, and `TERMINATED` from the transform and row-format tests.
Increment 33 moved `UNIQUE` and `VIEWS` because the new lateral-view test source
contains `unique2` and `lateralViews`; the exact-substring rule promotes them.
Increment 34 moved `BERNOULLI`, `BUCKET`, `REPEATABLE`, `SYSTEM`, `TABLESAMPLE`,
and `TARGET` from the sample tests. Increment 37 moved `CURRENT_TIME`,
`CURRENT_TIMESTAMP`, and `SCHEMA` because the inline-table test source contains
`current_timestamp()` and `schema.table`. Increment 39 moved `FLOAT` because the
lowercase-suffix test source contains `FLOAT(1.23)`. Increment 46 moved
`TBLPROPERTIES` because the DDL test and corpus sources contain it. Increment
47 moved `BUCKETS`, `CLUSTERED`, and `PARTITIONED` for the same reason.
Increment 48 moved `CASCADE`, `DATABASE`, `GLOBAL`, `PURGE`, `RESTRICT`, and
`VARIABLE` from the DROP tests and corpus. Increment 49 moved `BINDING`,
`COMPENSATION`, and `EVOLUTION` from the view tests and corpus. Increment 50
moved `CALLED`, `DEFINER`, `INVOKER`, `LANGUAGE`, `READS`, and `RETURNS` from
the function tests and corpus. Increment 51 moved `DBPROPERTIES`, `PARTITIONS`,
`RENAME`, `SECURITY`, and `UNSET` from the ALTER tests and corpus. Increment 52
moved `NAMESPACE` because the new `SqlNamespaceKind` test source contains the
substring; the SQL `NAMESPACE` keyword itself is not accepted. Increment 56
moved `OVERWRITE` from the INSERT tests. Increment 71 moved `MSCK` and
`REPAIR` from the repair tests and corpus; increment 72 moved `EXECUTE` and
`IMMEDIATE` from the execute-immediate test and corpus. Increment 73 moved
`DELAY`, `EXCLUSIVE`, `IDENTIFIED`, `INCLUSIVE`, `STREAM`, `SYSTEM_TIME`,
`SYSTEM_VERSION`, and `WATERMARK` from the relation-clause test source.
Increment 75 moved `QUESTION` to tested, so the missing list is empty;
increment 28 had already moved the three shift tokens to tested. Increment 79
moved `ANY_VALUE`, `CURRENT_PATH`, `CURRENT_USER`, `DATEDIFF`, `DATE_ADD`,
`DATE_DIFF`, `DAYOFYEAR`, `MILLISECONDS`, `NANOSECOND`, `NANOSECONDS`,
`SESSION_USER`, `TIMEDIFF`, `TIMESTAMPADD`, and `TIMESTAMPDIFF` from the
shared-core tests. Increment 80 moved `DATABASES`, `FILEFORMAT`, `HANDLER`,
`HENT_END`, `HENT_START`, `INPUTFORMAT`, `NAMESPACES`, `OUTPUTFORMAT`,
`SCHEMAS`, and `STORED` from the hint, directory, and SHOW-namespaces tests.
Increment 81 moved `ALWAYS`, `BIGINT`, `CONSTRAINT`, `DIRECTORIES`, `ENFORCED`,
`EXTERNAL`, `FOREIGN`, `GENERATED`, `IDENTITY`, `NORELY`, `RELY`, and `SKEWED`
from the constraint, generation, and create-table tests. Increment 82 moved
`COLLATIONS`, `DFS`, `FETCH`, `FLOW`, `INPATH`, `LOAD`, `MATERIALIZED`,
`PROCEDURE`, `PROCEDURES`, `ROLE`, `ROLES`, `STREAMING`, and `TOUCH` from the
final statement, pipeline, and SET tests.

**tested** (427)

```text
ADD, AFTER, AGGREGATE, ALL, ALTER, ALWAYS, AMPERSAND, ANALYZE, AND, ANTI, ANY, ANY_VALUE, APPROX,
ARRAY, ARROW, AS, ASC, ASTERISK, AT, BANG, BERNOULLI, BETWEEN, BIGINT, BINARY, BINARY_HEX, BINDING,
BOOLEAN, BOTH, BUCKET, BUCKETS, BY, BYTE, CACHE, CALL, CALLED, CASCADE, CASE, CAST, CATALOG,
CATALOGS, CHANGE, CHANGES, CHAR, CHARACTER, CHECK, CLEAR, CLOSE, CLUSTER, CLUSTERED, CODEGEN,
COLLATE, COLLATION, COLLATIONS, COLLECTION, COLON, COLUMN, COLUMNS, COMMA, COMMENT, COMMIT,
COMPENSATION, COMPUTE, CONCAT_PIPE, CONDITION, CONSTRAINT, CONTAINS, CONTINUE, COST, CREATE, CROSS,
CUBE, CURRENT, CURRENT_DATABASE, CURRENT_DATE, CURRENT_PATH, CURRENT_TIME, CURRENT_TIMESTAMP,
CURRENT_USER, CURSOR, DATA, DATABASE, DATABASES, DATE, DATEADD, DATEDIFF, DATE_ADD, DATE_DIFF, DAY,
DAYOFYEAR, DAYS, DBPROPERTIES, DEC, DECIMAL, DECLARE, DEFAULT, DEFAULT_PATH, DEFINED, DEFINER,
DELAY, DELETE, DELIMITED, DESC, DESCRIBE, DETERMINISTIC, DFS, DIRECTORIES, DIRECTORY, DISTANCE,
DISTINCT, DISTRIBUTE, DIV, DO, DOT, DOUBLE, DOUBLE_COLON, DROP, ELSE, END, ENFORCED, EQ, ESCAPE,
ESCAPED, EVOLUTION, EXACT, EXCEPT, EXCLUDE, EXCLUSIVE, EXECUTE, EXISTS, EXIT, EXPLAIN, EXTEND,
EXTENDED, EXTERNAL, EXTRACT, FALSE, FAT_ARROW, FETCH, FIELDS, FILEFORMAT, FILTER, FIRST, FLOAT,
FLOW, FOLLOWING, FOR, FOREIGN, FORMAT, FORMATTED, FROM, FULL, FUNCTION, FUNCTIONS, GENERATED,
GEOGRAPHY, GEOMETRY, GLOBAL, GROUP, GROUPING, GT, HANDLER, HAT, HAVING, HENT_END, HENT_START, HOUR,
HOURS, IDENTIFIED, IDENTIFIER, IDENTIFIER_KW, IDENTITY, IF, IGNORE, ILIKE, IMMEDIATE, IMPORT, IN,
INCLUDE, INCLUSIVE, INCREMENT, INDEX, INDEXES, INNER, INPATH, INPUT, INPUTFORMAT, INSENSITIVE,
INSERT, INT, INTEGER, INTERSECT, INTERVAL, INTO, INVOKER, IS, ITEMS, JOIN, JSON, KEY, KEYS,
LANGUAGE, LAST, LATERAL, LAZY, LEADING, LEAVE, LEFT, LEFT_BRACKET, LEFT_PAREN, LEVEL, LIKE, LIMIT,
LINES, LIST, LOAD, LOCAL, LOCATION, LOCK, LOGICAL, LONG, LT, MAP, MATCHED, MATERIALIZED, MAX, MERGE,
MICROSECOND, MICROSECONDS, MILLISECOND, MILLISECONDS, MINUS, MINUTE, MINUTES, MONTH, MONTHS, MSCK,
NAME, NAMESPACE, NAMESPACES, NANOSECOND, NANOSECONDS, NATURAL, NEAREST, NEQ, NEQJ, NEXT, NO, NONE,
NORELY, NOT, NSEQ, NULL, NULLS, NUMERIC, OF, OFFSET, ON, ONLY, OPEN, OPERATOR_PIPE, OPTION, OPTIONS,
OR, ORDER, OUT, OUTER, OUTPUTFORMAT, OVER, OVERLAY, OVERWRITE, PARTITION, PARTITIONED, PARTITIONS,
PATH, PERCENT, PERCENTLIT, PIPE, PIVOT, PLACING, PLUS, POSITION, PRECEDING, PRIMARY, PROCEDURE,
PROCEDURES, PROPERTIES, PURGE, QUALIFY, QUARTER, QUERY, QUESTION, RANGE, READ, READS, RECORDREADER,
RECORDWRITER, RECOVER, RECURSION, RECURSIVE, REDUCE, REFERENCES, REFRESH, RELY, RENAME, REPAIR,
REPEAT, REPEATABLE, REPLACE, RESET, RESPECT, RESTRICT, RETURN, RETURNS, RIGHT, RIGHT_BRACKET,
RIGHT_PAREN, RLIKE, ROLE, ROLES, ROLLUP, ROW, ROWS, SCHEMA, SCHEMAS, SECOND, SECONDS, SECURITY,
SELECT, SEMI, SEMICOLON, SEPARATED, SERDE, SERDEPROPERTIES, SESSION_USER, SET, SETMINUS, SETS,
SHIFT_LEFT, SHIFT_RIGHT, SHIFT_RIGHT_UNSIGNED, SHORT, SHOW, SIMILARITY, SINGLE, SKEWED, SLASH, SOME,
SORT, SORTED, SOURCE, SPECIFIC, SQL, SQLSTATE, START, STATISTICS, STORED, STREAM, STREAMING, STRING,
STRUCT, SUBSTR, SUBSTRING, SYNC, SYSTEM, SYSTEM_PATH, SYSTEM_TIME, SYSTEM_VERSION, TABLE, TABLES,
TABLESAMPLE, TARGET, TBLPROPERTIES, TEMPORARY, TERMINATED, THEN, TILDE, TIME, TIMEDIFF, TIMESTAMP,
TIMESTAMPADD, TIMESTAMPDIFF, TIMESTAMP_LTZ, TIMESTAMP_NTZ, TO, TOUCH, TRAILING, TRANSFORM, TRIM,
TRUE, TRUNCATE, TRY_CAST, TYPE, UNBOUNDED, UNCACHE, UNION, UNIQUE, UNKNOWN, UNPIVOT, UNRECOGNIZED,
UNSET, UPDATE, USE, USER, USING, VALUE, VALUES, VAR, VARCHAR, VARIABLE, VARIANT, VERSION, VIEW,
VIEWS, VOID, WATERMARK, WEEK, WEEKS, WHEN, WHERE, WINDOW, WITH, WITHIN, WITHOUT, WS, YEAR, YEARS,
ZONE
```

**implemented** (53)

```text
ARCHIVE, ASENSITIVE, ATOMIC, AUTHORIZATION, BACKQUOTED_IDENTIFIER, BEGIN,
BEGIN_DOLLAR_QUOTED_STRING, BIGDECIMAL_LITERAL, BIGINT_LITERAL, BRACKETED_COMMENT, COMPACT,
COMPACTIONS, CONCATENATE, CURRENT_SCHEMA, DECIMAL_VALUE, DOLLAR_QUOTED_STRING_BODY,
DOUBLEQUOTED_STRING, DOUBLE_LITERAL, ELSEIF, END_DOLLAR_QUOTED_STRING, EXCHANGE, EXPONENT_VALUE,
EXPORT, FLOAT_LITERAL, FOUND, GRANT, INTEGER_VALUE, ITERATE, LOCKS, LOOP, MACRO, MEASURE, METRICS,
MODIFIES, OVERLAPS, PRINCIPALS, REAL, REVOKE, ROLLBACK, SIMPLE_COMMENT, SMALLINT, SMALLINT_LITERAL,
SQLEXCEPTION, STRATIFY, STRING_LITERAL, TINYINT, TINYINT_LITERAL, TRANSACTION, TRANSACTIONS,
UNARCHIVE, UNLOCK, UNTIL, WHILE
```

**partial** (2)

```text
GTE, LTE
```

Fragments: `DOLLAR_QUOTED_TAG`, `DECIMAL_DIGITS`, `EXPONENT`, `DIGIT`, `LETTER`,
`UNICODE_LETTER`. They are implemented as helpers of the rules above.
The full per-rule table, including line numbers and literal alternatives, is
written to `conformance/out/grammar-matrix.md` by the tool. That directory is
gitignored; the tables above are the committed matrix.

## Coverage gate

`tool/gate.dart` asserts the merge criterion. It reads `conformance/out/l0.json`,
`oracle.json`, `grammar-matrix.json`, and the committed `conformance/expected.json`;
it fails closed when the outputs were produced from a different pin, then checks
the per-class parity, the parser-suite cases, the grammar coverage, and the L0
structural invariants. `--json` writes machine output. It exits 0 only when every
check passes.

| Check group | Threshold | Current | Result |
|---|---|---|---|
| SELECT parity | 100%, zero false accepts and rejects | 100.00%, 0 false accepts, 0 false rejects | PASS |
| WITH parity | 100%, zero false accepts and rejects | 100.00%, 0 false accepts, 0 false rejects | PASS |
| DDL parity | 100%, zero false accepts and rejects | 100.00%, 0 false accepts, 0 false rejects | PASS |
| DML parity | 100%, zero false accepts and rejects | 100.00%, 0 false accepts, 0 false rejects | PASS |
| SET parity | 100%, zero false accepts and rejects | 100.00%, 0 false accepts, 0 false rejects | PASS |
| DESCRIBE parity | 100%, zero false accepts and rejects | 100.00%, 0 false accepts, 0 false rejects | PASS |
| Other parity | 100%, zero false accepts and rejects | 100.00%, 0 false accepts, 0 false rejects | PASS |
| Parser-suite false accepts | 0 | 0 known, 0 unexpected | PASS |
| Grammar coverage, select | 100% of 146 rules | 100.00% | PASS |
| Grammar coverage, with | 100% of 20 rules | 100.00% | PASS |
| Grammar coverage, ddl | 100% of 200 rules | 100.00% | PASS |
| Grammar coverage, dml | 100% of 164 rules | 100.00% | PASS |
| Grammar coverage, set | 100% of 146 rules | 100.00% | PASS |
| Grammar coverage, describe | 100% of 150 rules | 100.00% | PASS |
| Grammar coverage, other | 100% of 250 rules | 100.00% | PASS |
| Parser rule count | 285 | 285 | PASS |
| Lexer non-fragment rule count | 482 | 482 | PASS |
| Round-trip failures | 0 | 0 | PASS |
| `Success` without AST | 0 | 0 | PASS |
| `Success` with errors | 0 | 0 | PASS |

The command exits 1 today. The gate rows are the whole merge criterion; the CI
job is a regression check, not the 100% gate.

The CI `conformance` job fetches the pinned tag, runs `tool/l0.dart --check`,
`tool/oracle.dart --check`, and `tool/grammar_matrix.dart --check`, then the
package tests. A change in the labels, alignment, parity, or grammar status
fails the job until `expected.json` is deliberately regenerated with
`--write-expected`. The 100% gate is run before merge, not in CI, because the
baseline does not meet it.

The SQLGlot/SQLFluff differential is a secondary cross-check. It is reported but
not gated and carries no percentage threshold. On the query class, SQLGlot
agreement is 79.25% and SQLFluff agreement is 82.88%. Neither tool is an oracle.

## Program plan

The staging is by statement class. Each class finishes with the same three
checks: 100% acceptance parity, zero false accepts and false rejects, and 100%
grammar coverage of the rules reachable from the class. The parser-suite reject
cases are the fourth check. The full language is the finish line.

1. Query class to 100%.
   - Validation false accepts are closed: SELECT false accepts are 0.
   - Set operations, `COLLATE`, star `EXCEPT`, pipe operators, grouping
     analytics, lambdas and named arguments, subscripts and field dereference,
     row constructors, `PIVOT`, `UNPIVOT`, the predicate rule, the
     semi-structured path, `EXTRACT`, the complex type grammar, the transform
     clause, lateral views, table sampling, the FROM-first query form, the
     query-level result clauses, inline-table names and row aliases, `QUALIFY`,
     adjacent string literals, multi-expression function calls with star
     arguments, the `all` column, identifier-lite multipart names, and the
     lowercase `d`/`f` numeric suffixes are closed.
   - The Hive variable template is a measurement exclusion, not a label; the
     query class has no remaining labelled cause.
   - Add parser-suite reject cases as each construct lands.
2. DDL to 100%: 2,075 labelled statements (2,079 minus 4 config-variant
   view-schema statements), 2,055 accepted, 20 rejected. The DDL class is
   complete: it accepts all 2,055 and rejects all 20 Spark rejects.
3. DML to 100%: 869 labelled statements, all accepted by Spark, and the
   parser accepts all 869. The class is complete.
4. Commands to 100%: SET (281), DESCRIBE/SHOW (173), and other (502).

The increments overlap because a statement can carry several gaps. The cause
counts are a first-gap view, not a partition. The query class has no remaining
labelled cause; the Hive variable template is a measurement exclusion. Set operations,
validation, collation, star `EXCEPT`, pipe operators, grouping analytics,
binary literals, function-call suffixes, sort-item null ordering, lambdas,
named arguments, subscripts and field dereference, row constructors, `PIVOT`,
`UNPIVOT`, the predicate rule (including `IN (*)` wildcard lists), the
semi-structured colon path, `EXTRACT`, the complex type grammar, the transform
clause, lateral views, table sampling, the FROM-first query form, the
query-level result clauses, inline-table names and row aliases, `QUALIFY`,
adjacent string literals, multi-expression calls with star arguments, the `all`
column, identifier-lite multipart names and aliases, identifier-lite
table-function names, pipe aggregate `group by` aliases, repeated pipe `WINDOW`
clauses, parenthesized star items, and the lowercase `d`/`f` numeric suffixes
are complete.

## Known gaps

The parser implements a query with `SELECT [ALL | DISTINCT]` (where `all` is a
column name when a comma follows), `FROM` relation
lists with joins, `WHERE`, `GROUP BY` with grouping analytics (`ROLLUP`,
`CUBE`, `GROUPING SETS`, and the `WITH`/suffix forms), `HAVING`, set operations
(`UNION`/`INTERSECT`/`EXCEPT`/`MINUS` with `ALL`/`DISTINCT`), binary
`X'...'` literals, function calls with multiple arguments (each optionally a
`*`/`qualifier.*` star) and `WITHIN GROUP`/`FILTER`/`OVER`, window
frames and named `WINDOW` clauses, sort items with `NULLS FIRST`/`LAST`,
lambdas, named function and table-function arguments, subscripts
(`base[index]`) and field dereference (`base.field`), row constructors
(`(a, b, ...)`), `PIVOT`, `UNPIVOT`, the full predicate rule (`[NOT] BETWEEN`,
`IN` including `IN (*)`, `RLIKE`, `LIKE`/`ILIKE` with quantified lists and
`ESCAPE`, `IS [NOT]
NULL`/`TRUE`/`FALSE`/`UNKNOWN`/`DISTINCT FROM`, and the prefix `!`),
semi-structured extraction (`base:path` with the JSON-like path), complex types
(`ARRAY`, `MAP`, `STRUCT` with nested fields, `GEOGRAPHY`/`GEOMETRY`), `EXTRACT`,
identifier-lite parts in multipart names (`IDENTIFIER('s').tab`),
transform clauses (`SELECT TRANSFORM (...)`, `MAP`, `REDUCE`, with the
delimited and SERDE row-format grammar, the output list, and the record
reader/writer strings), lateral views (`LATERAL VIEW [OUTER] generator(...)
alias [AS columns]`), table sampling (`TABLESAMPLE` with `PERCENT`, `ROWS`,
`BUCKET ... OUT OF`, `REPEATABLE`, and the pipe form), FROM-first queries
(`FROM fromClause body*` with select and transform bodies), query-level
`CLUSTER BY`, `DISTRIBUTE BY`, and `SORT BY`, `QUALIFY` after the window
clause, adjacent string literals (`stringLit : singleStringLit+`), parentheses,
`TABLE`, `VALUES`, query-level
`ORDER BY`/`LIMIT`/`OFFSET`, and the pipe `ORDER BY`/`LIMIT`/`OFFSET`
organization.

The `SET`, `DESCRIBE`/`SHOW`, and `EXECUTE IMMEDIATE` command families are
implemented. The remaining gaps:

Not implemented:

- `MERGE WITH SCHEMA EVOLUTION`, `WHEN NOT MATCHED BY TARGET`,
  `INSERT OVERWRITE` inside a multi-insert branch,
  `CREATE OR REPLACE TABLE`, and a `WITH` prefix on a
  `DELETE`/`UPDATE`/`MERGE`.
- The `ARRAY`/`MAP` constructors. The complex *types* (`ARRAY<...>`,
  `MAP<...>`, `STRUCT<...>`, `VARIANT`) are in scope.
- Lowercase `l`, `s`, `y`, and `bd` numeric suffixes stay identifiers; only
  the floating `d`/`f` suffixes are added. The corpus has no lowercase
  integer-suffix literal, and the signed boundary `-128y` needs a separate
  signed-range change.
- `select v:*`; the colon path itself is in scope.
- DDL `CREATE FUNCTION ... RETURN <lambda>`. The named `TABLE(...)`
  table-function argument is implemented; the plain name form keeps its
  previous `SqlFunctionCall(TABLE, [name])` AST so the accepted statements do
  not change.
- DDL collation in `CREATE TABLE ... COLLATE` and `ALTER ... COLLATE`; the
  view `DEFAULT COLLATION` and the routine characteristic are implemented.
- Duplicate namespace clauses parse, matching the pinned grammar's repeated
  clause group;
  Spark's `AstBuilder` rejects a duplicate `COMMENT`, `LOCATION`,
  `DEFAULT COLLATION`, or properties clause. This parser keeps the first
  comment, location, and collation and merges the property lists.
- Pipe right sides that need a CTE, and the pipe result clauses combined with
  `LIMIT` or `OFFSET` in the same pipe. A pipe right side that is itself a
  FROM statement is invalid syntax, not a gap.
- The from-clause-level `pivotClause? unpivotClause?` pair after a `LATERAL
  VIEW`. The relation extension consumes pivot and unpivot clauses, so the
  pinned from-clause-level slots are covered by the extension and the
  from-clause-level both-clause check is not separately enforced.
- `spark.sql.parser.singleCharacterPipeOperator.enabled=false`,
  `spark.sql.legacy.bangEqualsNot=true`, and
  `spark.sql.legacy.viewSchemaBindingMode=false`. The two pipe statements, the
  five infix-`!` statements, and the four view-schema statements are excluded
  from the labelled corpus, as are the nine inner-execution `EXECUTE IMMEDIATE`
  blocks and the one pre-substitution Hive template (denominator 16,530).
- Quantified comparison operators (`= ANY (...)`, `> ALL (...)`) are not in
  Spark 4.2.1; only the `LIKE`/`ILIKE` quantified forms exist.
- A bare alias that is also a clause keyword. The shared bare-alias stop set is
  a substitute for Spark's parse-token prediction: `PIVOT (sum(a) for FOR b IN
  (...))`, an aggregate explicitly aliased `for`, rejects here and parses in
  Spark because the stop set ends the alias at `for`. No labelled statement
  uses such an alias; the limitation is the same one that applies to bare
  aliases in a select list. `SELECT`, `MAP`, and `REDUCE` are also excluded as
  implicit table aliases, and `SELECT` as a bare select alias, because they
  start a FROM-statement body; an explicit `AS` alias still parses.
- Interval arithmetic semantics and timezone conversion.
- `SQL_standard_keyword_behavior=true`. The parser does not expose the flag: the
  345-alternative `ansiNonReserved` list is out of scope and needs a keyword
  table the subset does not have.
- Eager inline-table evaluation is emulated only for a string literal cast to an
  integer type. The emulation diverges in both directions. It uses Dart's
  `int.tryParse`, which trims whitespace (as Spark does) but also accepts the
  `0x` prefix, so `VALUES(CAST('0x10' AS INT))` parses here and Spark rejects
  it; `UTF8String.toInt` is decimal-only. Spark also rejects foldable failures
  such as `1 / 0`, `CAST('x' AS DATE)`, and integer target width or range
  overflow, which this parser accepts as ordinary inline tables. The rejection
  of the `postgreSQL/window_part4.sql:38` statement comes from closing the
  `VALUES` table-function fallback, not from committing the inline-table error:
  the failed cast check and the failed fallback are both required for the
  rejection.

The 99 validation false accepts are fixed. The earlier "tool strictness" set is
corrected: the results show `ParseException` for
`SELECT '2147483648' :: BINT` and `SELECT '2147483648' :: SELECT`, and the parser
now rejects both.

The increment-11 report said "no other statement changed". The accurate
statement is: no labelled label changed; the inline-table AST forms changed.
The two statements that previously parsed as `SqlTableFunction(VALUES, ...)` now
reject, and `postgreSQL/window_part4.sql:38` stays rejected.

The splitter classifies `WITH ... INSERT`/`UPDATE`/`DELETE`/`MERGE` as DML and
`WITH ... SELECT` as `with`. `TABLE`, `VALUES`, and parenthesized query
statements are classified `select`. The class move changes the select
denominator to 12,375 and the query denominator to 12,647; the 241 moved
statements are 20 true accepts, 190 false rejects, and 31 true rejects.

## Reproduce

```bash
cd rumil_sql
printf 'dependency_overrides:\n  rumil:\n    path: ../rumil\n' > pubspec_overrides.yaml
dart pub get

dart run tool/fetch_reference.dart
dart run tool/l0.dart                    # splits, parses, writes l0.json
dart run tool/oracle.dart                # labels, aligns, parses, writes oracle.json
dart run tool/grammar_matrix.dart        # writes grammar-matrix.json and .md
dart run tool/l0.dart --check
dart run tool/oracle.dart --check
dart run tool/grammar_matrix.dart --check

dart run tool/gate.dart                  # exits 1 until every class is at 100%
dart run tool/gate.dart --json

dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
dart doc
```

`tool/differential.py` remains the secondary SQLGlot/SQLFluff run. It needs a
Python environment with `sqlglot==30.35.0` and `sqlfluff==4.5.0`; it is not a CI
dependency.

## History

The baseline at commit 9848d39 reported 318 tests and a differential gate of
78.1% query acceptance and 82.9% SQLFluff agreement. That gate measured
agreement with two third-party parsers, not with Spark. This increment replaces
it with Spark's recorded parser outcomes. The differential remains as a
cross-check and carries no threshold.

The L0 table after increment 7: 18,836 statements; 10,528 `Success`, 1,843
`Partial`, 280 `Failure`, and 6,426 skipped. The L0 checks remain zero. The
statement SHA-256 remains
`3189abfd38344c8fc6069222c9a3f4039530d75331bfba3e234602f4e61848d2`.

Increments 1-3 moved SELECT acceptance from 6,888 to 9,697 statements. The
subquery increment moved it from 9,172 to 9,697. Increment 4 moved it to 9,598
because the 99 false accepts are no longer `Success`. Those numbers are
acceptance rates, not parity; the oracle tables above are the primary measure.

Increment 5 added set operations and query-level organization, nested block
comments, and the `WITH ... INSERT` class correction. SELECT true accepts moved
from 9,598 to 10,117, SELECT false rejects from 2,354 to 1,835, and SELECT parity
from 80.60% to 84.88%. The set-operation cause fell from 404 to 19; the
nested-comment false rejects in `comments.sql` fell from 5 to 0. The statement
SHA-256 did not change.

Increment 6 added the expression and type `COLLATE`, the star `EXCEPT` clause,
and the query-class fix for `TABLE`, `VALUES`, and parenthesized queries.
Overall true accepts moved from 10,137 to 10,348 and overall false rejects from
6,141 to 5,930. The `COLLATE` cause fell from 194 to 0 and the star-`EXCEPT`
cause from 19 to 0. The class move added 241 statements to `select`; the query
denominator is 12,647. SELECT parity is 85.34%, query parity 83.54%, and overall
parity 64.17%. The statement SHA-256 did not change.

Increment 7 added the `|>` and `|` pipe operators, the pipe AST and
validations, and the single-character-pipe config-region exclusion. The labelled
denominator moved from 16,551 to 16,549. Overall true accepts moved from 10,348
to 10,526 and overall false rejects from 5,930 to 5,751. The pipe cause fell
from 140 to 0. SELECT parity is 86.79%, query parity 84.95%, and overall parity
65.25%. The statement SHA-256 did not change.

Increment 8 added grouping analytics and the five increment-7 corrections. The
`SqlNamed` type is removed; the three group-by fields are `List<SqlGrouping>`.
SELECT true accepts moved from 10,526 to 10,678 and SELECT false rejects from
1,635 to 1,483; overall true accepts moved from 10,526 to 10,678 and overall
false rejects from 5,751 to 5,599. The grouping-sets cause fell from 132 to 0.
SELECT parity is 88.01%, query parity 86.15%, and overall parity 66.17%. The
grid now has 285 rules and 1,552 alternatives after the extractor fix. The
statement SHA-256 remains
`3189abfd38344c8fc6069222c9a3f4039530d75331bfba3e234602f4e61848d2`.

Increment 9 added `X'...'`/`x'...'` binary literals and the increment-8
corrections. The four empty `GROUPING SETS ()` statements now reject. SELECT
true accepts moved from 10,678 to 10,797 and SELECT false rejects from 1,483 to
1,364; overall true accepts moved to 10,797 and overall false rejects to 5,480.
The `hex/binary` cause fell from 123 to 1. The status audit moved the matrix to
54 tested, 5 implemented, 14 partial, 211 missing, and 1 out-of-scope rule.
SELECT parity is 88.98%, query parity 87.09%, and overall parity 66.89%. The
statement SHA-256 did not change.

Increment 10 added `WITHIN GROUP` and `FILTER` to function calls and
`NULLS FIRST`/`LAST` to the shared sort item. SELECT true accepts moved from
10,797 to 11,009 and SELECT false rejects from 1,364 to 1,152; overall true
accepts moved to 11,009 and overall false rejects from 5,480 to 5,268. `FILTER` fell from
86 to 0, `WITHIN GROUP` from 100 to 6, and `nulls ordering` from 48 to 9.
SELECT parity is 90.69%, query parity 88.77%, and overall parity 68.17%. The
matrix moved to 55 tested, 5 implemented, 13 partial, 211 missing, and 1
out-of-scope rule. The statement SHA-256 did not change.

Increment 11 completed the window specification: `ROWS`/`RANGE` frames, the
named `WINDOW` clause, `OVER` references, and the identifier-lite names. The
`SqlWindow` node was replaced by `SqlWindowSpec`, `SqlWindowFrame`, and the
frame-bound hierarchy; `SqlSelect.windows` and `SqlPipeSelect.windows` carry
the clause entries. SELECT true accepts moved from 11,009 to 11,197 and SELECT
false rejects from 1,152 to 964. The `window frame` cause fell from 82 to 0 and
`window` from 50 to 0. SELECT parity is 92.21%, query parity 90.26%, and overall
parity 69.30%. The matrix derivation moved to 54 tested, 4 implemented, 19
partial, 207 missing, and 1 out-of-scope rule. The statement SHA-256 did not
change.

Increment 12 added `->` lambdas and `=>` named arguments, the `ARROW` and
`FAT_ARROW` lexer tokens, `SqlLambda`, `SqlNamedArgument`, and the inline-table
cast correction. SELECT true accepts moved from 11,197 to 11,290 and SELECT
false rejects from 964 to 871. The `lambda` first cause fell from 101 to 9;
`functionArgument` is 2 of 2 and `namedArgumentExpression` is 1 of 1. SELECT
parity is 92.96%, query parity 90.99%, and overall parity 69.87%. The matrix
moved to 56 tested, 4 implemented, 20 partial, 204 missing, and 1 out-of-scope
rule; the lexer moved to 254 tested, 218 implemented, 2 partial, and 8 missing.
The statement SHA-256 did not change. False accepts remain 0.

Increment 13 added subscripts and the general field dereference: the
`LEFT_BRACKET` and `RIGHT_BRACKET` lexer tokens, `SqlSubscript` and
`SqlDereference`, and the column-merge rule for a name base. SELECT true accepts
moved from 11,290 to 11,364 and SELECT false rejects from 871 to 797. The
`subscript` first cause fell from 76 to 17; the 17 are colon-path statements.
SELECT parity is 93.56%, query parity 91.58%, and overall parity 70.31%.
`primaryExpression` is 15 of 30; the lexer moved to 257 tested, 217 implemented,
2 partial, and 6 missing. The statement SHA-256 did not change. False accepts
remain 0.

Increment 14 added row constructors, `PIVOT`, and `UNPIVOT`, and corrected the
increment-13 subscript wording. SELECT true accepts moved from 11,364 to 11,472
and SELECT false rejects from 797 to 689. The `pivot` first cause fell from 64
to 0 and `unpivot` from 11 to 0; `lambda` fell from 9 to 6 and `subquery` from
76 to 62. SELECT parity is 94.43%, query parity 92.43%, and overall parity
70.97%. `primaryExpression` is 16 of 30; the matrix moved to 71 tested, 4
implemented, 20 partial, 189 missing, and 1 out-of-scope rule, and the lexer to
260 tested, 214 implemented, 2 partial, and 6 missing. The statement SHA-256 did
not change. False accepts remain 0.

Increment 15 completed the predicate rule: `ILIKE`, the quantified
`LIKE`/`ILIKE` lists, `ESCAPE`, `RLIKE`, `IS [NOT] TRUE|FALSE|UNKNOWN`,
`IS [NOT] DISTINCT FROM`, the prefix `!` with the `BANG` lexer token, the
`SqlLike` pattern retype, and the new predicate nodes. The empty `IN` and
quantified lists reject, matching Spark's parser rather than the charter's
premise that the analysis rejects them. The `bangEqualsNot` region removes five
statements, so the labelled denominator is 16,544. SELECT true accepts moved
from 11,472 to 11,600 and SELECT false rejects from 689 to 556 over 12,368
labelled SELECT statements. The `predicate` first cause fell from 54 to 5 and
`ILIKE` from 46 to 0; the last grouping `IS DISTINCT FROM` statement parses.
SELECT parity is 95.50%, query parity 93.48%, and overall parity 71.76%.
`predicate` is 9 of 9 and `errorCapturingNot` 2 of 2; the matrix moved to 73
tested, 4 implemented, 19 partial, 188 missing, and 1 out-of-scope rule, and the
lexer to 265 tested, 210 implemented, 2 partial, and 5 missing. The statement
SHA-256 did not change. False accepts remain 0. The ILIKE labeller test input
changed from `ILIKE ALL ('%x%')` to `ILIKE ALL ('%x%',)` because the original
statement now parses; the assertion is unchanged.

Increment 16 added the semi-structured colon path: the `COLON` lexer token, the
JSON path grammar and its five rules, and `SqlSemiStructuredExtract` with the
canonical `$` path and the last-named-element alias. SELECT true accepts moved
from 11,600 to 11,637 and SELECT false rejects from 556 to 519. The `symbol :`
first cause fell from 38 to 18; the 18 are geospatial
`::GEOGRAPHY(ANY)`/`::GEOMETRY(ANY)` casts (they parse from increment 18).
`subscript` fell from 17 to 0.
SELECT parity is 95.80%, query parity 93.77%, and overall parity 71.98%.
`primaryExpression` is 17 of 30; the matrix moved to 78 tested, 4 implemented,
19 partial, 183 missing, and 1 out-of-scope rule, and the lexer to 267 tested,
209 implemented, 2 partial, and 4 missing. The statement SHA-256 did not change.
False accepts remain 0. The corpus mapping's source count is corrected: the
203-file tree had 83 distinct `-- Source:` paths and 83 mapping rows, not 84;
this increment adds `variant-field-extractions.sql`, so the current mapping is
215 files and 84 sources.

Increment 17 added `EXTRACT(field FROM source)` as `SqlExtract`, with a
curated clause-word check on the field and the semi-structured path name
positions (retracted in increment 18). SELECT true accepts moved from 11,637 to
11,723 and SELECT false rejects from 519 to 433. The `EXTRACT` first cause fell
from 52 to 0; `interval` fell from 33 to 19 and `typed literal` from 20 to 0.
SELECT parity is 96.50%, query parity 94.45%, and overall parity 72.50%.
`primaryExpression` is 18 of 30; `simpleIdentifier` is tested and
`simpleStrictIdentifier` is 3 of 4, so the matrix moved to 79 tested, 3
implemented, 20 partial, 182 missing, and 1 out-of-scope rule; the lexer moved
to 274 tested, 202 implemented, 2 partial, and 4 missing. The statement SHA-256
did not change. False accepts remain 0. The increment-16 report's canonical path
for a backticked first part is corrected to `` $.`field.name` `` (the
implementation already produced it).

Increment 18 completed the `dataType` grammar: `ARRAY`/`MAP`/`STRUCT` with
nested types and fields (required name, optional colon, `NOT NULL` or `! NULL`,
`COMMENT`), `GEOGRAPHY`/`GEOMETRY(ANY|srid)`, `VARIANT`, and the additive
`SqlType` and `SqlStructField` fields. Correction A retracted increment 17's
curated clause-word rejection: the EXTRACT field and the path name positions
accept every word keyword again, while the path commit stays. Correction B
aligned the complex-type grammar with the builder: bare `ARRAY`/`MAP`/`STRUCT`
reject, `STRUCT<>` is the only empty form, every struct field has a name,
`! NULL` is accepted, and a single-part `IDENTIFIER('...')` is a field name.
SELECT true accepts
moved from 11,723 to 11,776 and SELECT false rejects from 433 to 380.
`symbol :` fell from 18 to 0, `identifier as` from 20 to 2, and `array` from 25
to 15; the remaining `array` and `struct` statements are generator multi-alias
and the `STRUCT(...)` constructor. SELECT parity is 96.93%, query parity
94.87%, and overall parity 72.82%. `dataType` is 4 of 4,
`nonTrivialPrimitiveType` 9 of 9, `trivialPrimitiveType` 18 of 18, and
`complexColType`/`complexColTypeList` are tested; the matrix moved to 84
tested, 3 implemented, 19 partial, 178 missing, and 1 out-of-scope rule, and
the lexer to 278 tested, 198 implemented, 2 partial, and 4 missing. The
statement SHA-256 did not change. False accepts remain 0.

Increment 19 added `OFFSET expression` to `queryOrganization` and the pipe
organization. `SqlQuery` gains `offset` (`SqlOffset`), `SqlPipeLimit` carries an
optional offset, and `SqlPipeOffset` covers the offset-only pipe. `LIMIT ALL
OFFSET n`, `LIMIT n OFFSET m`, `ORDER BY ... OFFSET n`, and `OFFSET n` parse,
including in subqueries; `OFFSET` before `LIMIT` or `ORDER BY` rejects, and a
pipe rejects ORDER BY combined with LIMIT or OFFSET. SELECT true accepts moved
from 11,776 to 11,829 and SELECT false rejects from 380 to 327. The
`identifier offset` first cause fell from 44 to 0 and `subquery` from 61 to 54;
`symbol |` fell from 13 to 12. The 53 newly accepted statements are 21 in
`in-limit.sql`, 12 in `subquery-offset.sql`, 10 in `exists-orderby-limit.sql`,
6 in `postgreSQL/limit.sql`, and 4 in `pipe-operators.sql`. SELECT parity is
97.36%, query parity 95.29%, and overall parity 73.14%. The matrix moved
`queryOrganization` from partial to tested: 85 tested, 3 implemented, 18
partial, 178 missing, and 1 out-of-scope rule. The statement SHA-256 did not
change. False accepts remain 0.

Increment 20 added `TRY_CAST(expression AS dataType)` with `SqlCast.tryCast`
set true; `CAST` and the `::` postfix stay false. `TRY_CAST(a, b)` and
`TRY_CAST(x)` remain function calls, and the type validation is the same.
All 29 SELECT statements in `try_cast.sql` parse; the `try_cast` first cause
fell from 27 to 0 and `interval` from 19 to 17. SELECT true accepts moved from
11,829 to 11,858 and SELECT false rejects from 327 to 298. SELECT parity is
97.59%, query parity 95.52%, and overall parity 73.32%. The 29 new corpus files
bring the corpus to 264 files and 89 upstream sources. The lexer's `TRY_CAST`
rule moved from implemented to tested: 279 tested, 197 implemented, 2 partial,
and 4 missing. The parser status is unchanged at 85 tested, 3 implemented, 18
partial, 178 missing, and 1 out-of-scope rule. The statement SHA-256 did not
change. False accepts remain 0.

Increment 21 added the single-string typed interval `INTERVAL '...'` as
`SqlTypedLiteralKind.interval`. The parser tries the unquoted interval before
the typed literal, so `INTERVAL '2' YEAR` stays an unquoted interval. The string
is trimmed, one optional leading `interval` word is stripped, and the existing
unit, sign, range, and mixed-unit validation runs. The 17 target statements
parse, and 17 `VALUES` statements whose single-string intervals were the
secondary gap also parse, so SELECT true accepts moved from 11,858 to 11,892 and
SELECT false rejects from 298 to 264. The `interval` first cause fell from 17 to
0 and `inline table` from 27 to 10. SELECT parity is 97.87%, query parity 95.79%,
and overall parity 73.53%. The 17 new corpus files bring the corpus to 281 files
and 89 upstream sources. `literalType` moved to 8 of 8 tested: the parser status
is 86 tested, 3 implemented, 17 partial, 178 missing, and 1 out-of-scope rule;
the lexer is unchanged at 279 tested and 197 implemented. The statement SHA-256
did not change. False accepts remain 0.

Increment 22 added select-item alias lists `expr AS (name, ...)` as
`SqlMultiAlias`. The bare list spelling stays out of scope; every corpus
statement uses `AS`. The 17 generator statements parse, so the `array` first
cause fell from 15 to 0 and `identifier as` from 2 to 0. SELECT true accepts
moved from 11,892 to 11,909 and SELECT false rejects from 264 to 247. SELECT
parity is 98.00%, query parity 95.93%, and overall parity 73.63%. The 17 new
corpus files bring the corpus to 298 files and 90 upstream sources.
`namedExpression` moved from partial to tested: the parser status is 87 tested,
3 implemented, 16 partial, 178 missing, and 1 out-of-scope rule. The lexer is
unchanged at 279 tested and 197 implemented. The statement SHA-256 did not
change. False accepts remain 0.

Increment 23 added `JOIN ... NEAREST BY`. `SqlJoin` and `SqlPipeJoin` gain a
`SqlNearestBy` with `APPROX`/`EXACT`, the default `k = 1`, `DISTANCE`/
`SIMILARITY`, and the ranking expression. The builder checks run at parse time:
`LATERAL` and `NATURAL` reject, only `INNER` and `LEFT OUTER` join types are
allowed, and `k` must be between 1 and 100000. The 15 accepted nearest
statements parse, so the `join` first cause fell from 23 to 10 (the remaining
`TRANSFORM ... USING` statements) and `subquery` from 54 to 52. SELECT true
accepts moved from 11,909 to 11,924 and SELECT false rejects from 247 to 232.
SELECT parity is 98.12%, query parity 96.04%, and overall parity 73.72%. The 15
new corpus files bring the corpus to 313 files and 91 upstream sources.
`nearestByClause` moved from missing to tested: the parser status is 88 tested,
3 implemented, 16 partial, 177 missing, and 1 out-of-scope rule. The lexer
moved to 285 tested and 191 implemented. The statement SHA-256 did not change.
False accepts remain 0.

Increment 24 added the string-function special forms `TRIM`, `SUBSTRING`/
`SUBSTR`, `OVERLAY`, and `POSITION` as `SqlTrim`, `SqlSubstring`,
`SqlOverlay`, and `SqlPosition`. The comma calls keep their old function-call
shape. The 28 corpus statements parse, so `fromClause` fell from 12 to 0,
`literal` from 9 to 0, `identifier placing` from 4 to 0, and `predicate` from 5
to 2 (the two `IN (*)` forms). The same increment accepts `NATURAL JOIN ...
NEAREST` and a nearest join without an explicit alias, while a plain alias
named `APPROX` or `EXACT` still parses. SELECT true accepts moved from 11,924 to
11,952 and SELECT false rejects from 232 to 204. SELECT parity is 98.35%, query
parity 96.27%, and overall parity 73.89%. The 28 new corpus files bring the
corpus to 341 files and 92 upstream sources. `primaryExpression` is 22 of 30;
the parser status is 88 tested, 3 implemented, 16 partial, 177 missing, and 1
out-of-scope rule. The lexer moved to 289 tested and 187 implemented. The
statement SHA-256 did not change. False accepts remain 0.

Increment 25 added the `STRUCT(...)` constructor as `SqlStruct`, with expression
arguments, decoded `AS` names, explicit star arguments, and the empty form.
`SUBSTRING`/`SUBSTR` comma forms now lower to `SqlSubstring`; `TRIM(s)`,
`POSITION(a, b)`, and `OVERLAY(a, b, c)` remain function calls. The 10 struct
statements parse, so the `struct` first cause fell from 10 to 0. SELECT true
accepts moved from 11,952 to 11,962 and SELECT false rejects from 204 to 194.
SELECT parity is 98.43%, query parity 96.35%, and overall parity 73.95%. The 10
new corpus files bring the corpus to 351 files and 94 upstream sources.
`primaryExpression` is 23 of 30; the parser status stays 88 tested, 3
implemented, 16 partial, 177 missing, and 1 out-of-scope rule. The lexer is
unchanged at 289 tested and 187 implemented. The statement SHA-256 did not
change. False accepts remain 0.

Increment 26 added the simple `CASE value WHEN ... THEN ... [ELSE ...] END`
form with `SqlCase.caseValue`; the searched form keeps `caseValue == null` and
its existing AST and `toString`. The 9 case statements parse, so the `case`
first cause fell from 9 to 0. SELECT true accepts moved from 11,962 to 11,971
and SELECT false rejects from 194 to 185. SELECT parity is 98.50%, query parity
96.42%, and overall parity 74.00%. The 9 new corpus files bring the corpus to
360 files and 96 upstream sources. `primaryExpression` is 24 of 30; the parser
status stays 88 tested, 3 implemented, 16 partial, 177 missing, and 1
out-of-scope rule. The lexer is unchanged at 289 tested and 187 implemented.
The statement SHA-256 did not change. False accepts remain 0.

Increment 27 added `IGNORE NULLS` and `RESPECT NULLS` between the optional
`FILTER` and the optional `OVER` on a function call. `SqlFunctionCall.nulls`
defaults to none, so existing calls keep their AST and `toString`. The suffix
also parses without `OVER`. The 9 window statements parse, so the `nulls
ordering` first cause fell from 9 to 0. SELECT true accepts moved from 11,971 to
11,980 and SELECT false rejects from 185 to 176. SELECT parity is 98.58%, query
parity 96.49%, and overall parity 74.06%. The 9 new corpus files bring the
corpus to 369 files and 96 upstream sources. The parser status is unchanged at
88 tested, 3 implemented, 16 partial, 177 missing, and 1 out-of-scope rule. The
lexer moved to 291 tested and 185 implemented. The statement SHA-256 did not
change. False accepts remain 0.

Increment 28 added the shift operators `<<`, `>>`, and `>>>` at the grammar's
shift level, between additive and `&`. The operators match contiguous source
text, so `a > > b` and `a < < b` are not shifts, and the complex-type `>>` close
is unchanged. The 9 bitwise statements parse, so the `shift` first cause fell
from 9 to 0. SELECT true accepts moved from 11,980 to 11,989 and SELECT false
rejects from 176 to 167. SELECT parity is 98.65%, query parity 96.56%, and
overall parity 74.11%. The 9 new corpus files bring the corpus to 378 files and
96 upstream sources. `shiftOperator` is 3 of 3 tested: the parser status is 89
tested, 3 implemented, 16 partial, 176 missing, and 1 out-of-scope rule. The
lexer moved to 294 tested, 185 implemented, 2 partial, and 1 missing. The
statement SHA-256 did not change. False accepts remain 0.

Increment 29 added `TABLE(table) [AS? alias] [partitioning]` as a
table-function argument, with `SqlTableArgument` carrying the table or query,
alias, partition expressions, sort keys, and `WITH SINGLE PARTITION`. The 10
target UDTF statements parse, and 8 more clear as secondary effects: 6
`UDTFInvalid...` statements with the same partition/single-partition forms and
2 `TABLE(SELECT ...)` query arguments. The `identifier partition` first cause
fell from 10 to 0 and `subquery` from 52 to 50. SELECT true accepts moved from
11,989 to 12,007 and SELECT false rejects from 167 to 149. SELECT parity is
98.80%, query parity 96.70%, and overall parity 74.22%. The 10 new corpus files
bring the corpus to 388 files and 96 upstream sources.
`functionTableSubqueryArgument` is 3 of 3, `tableArgumentPartitioning` is 1 of
1, and `functionTableArgument` is 2 of 2 tested: the parser status is 92 tested,
3 implemented, 15 partial, 174 missing, and 1 out-of-scope rule. The lexer moved
to 295 tested and 184 implemented. The statement SHA-256 did not change. False
accepts remain 0.

Increment 30 added the non-recursive `WITH` prefix as `SqlWith` and `SqlCte`.
The prefix applies at the top level and inside subqueries; `SqlSubquery`,
`SqlScalarSubquery`, `SqlInSubquery`, and `SqlExists` keep their current fields.
The WITH class moved from 0 true accepts / 268 false rejects to 140 / 128; the
128 are 121 recursive CTEs plus 7 non-recursive statements outside the CTE
grammar (multi-INSERT DML, four dynamic `IDENTIFIER(...)` forms, a `FROM`-pipe
body, and `TRANSFORM ... USING`). The 4 true rejects stay rejected, and
`WITH RECURSIVE`, `MAX RECURSION LEVEL` without RECURSIVE, duplicate CTE names,
empty alias lists, and `WITH ... INSERT` reject. The `subquery` first cause fell
from 50 to 6. SELECT true accepts moved from 12,007 to 12,051 and SELECT false
rejects from 149 to 105; overall true accepts moved to 12,191 and false rejects
to 4,081. SELECT parity is 99.15%, query parity 97.05%, and overall parity
75.33%. The 10 new corpus files bring the corpus to 398 files and 99 upstream
sources. `ctes` and `namedQuery` are tested: the parser status is 94 tested, 3
implemented, 15 partial, 172 missing, and 1 out-of-scope rule. The lexer moved
to 296 tested and 183 implemented. The statement SHA-256 did not change. False
accepts remain 0.

Increment 31 added `WITH RECURSIVE` and `MAX RECURSION LEVEL n` to the CTE
prefix. `SqlWith.recursive` and `SqlCte.maxRecursionLevel` carry the two written
forms; a non-recursive CTE keeps its old AST and `toString`. `MAX RECURSION
LEVEL` still requires `RECURSIVE`, and the empty alias list and duplicate-name
cases stay rejected. WITH true accepts moved from 140 to 260 and false rejects
from 128 to 8; the 4 true rejects stay. The `subquery` first cause fell from 6
to 5. SELECT true accepts moved from 12,051 to 12,052 and SELECT false rejects
from 105 to 104; overall true accepts moved to 12,312 and false rejects to 3,960.
SELECT parity is 99.16%, WITH parity 97.06%, query parity 99.11%, and overall
parity 76.06%. The 8 remaining WITH false rejects are outside the CTE query
grammar: two multi-INSERT DML bodies, four dynamic `IDENTIFIER(...)` forms, a
`FROM`-pipe body, and a `TRANSFORM ... USING` body. The 6 new corpus files bring
the corpus to 404 files and 100 upstream sources. `ctes` and `namedQuery` stay
tested; the parser status is unchanged at 94 tested, 3 implemented, 15 partial,
172 missing, and 1 out-of-scope rule. The lexer is unchanged at 296 tested and
183 implemented. The statement SHA-256 did not change. False accepts remain 0.

Increment 32 added the transform clause as `SqlTransform`: `SELECT TRANSFORM
(...)`, `MAP`, and `REDUCE`, each with the optional input and output
`ROW FORMAT`, `RECORDWRITER`/`RECORDREADER`, the `USING` script, and the
optional output list. The body carries FROM, WHERE, GROUP BY, HAVING, and
WINDOW; the query-level organization stays on `SqlQuery`. The builder's three
checks run at parse time: no `DISTINCT`/`ALL`, no SERDE format, and a
newline-only `LINES TERMINATED BY`. `transform` fell from 20 to 0 and `join`
from 10 to 0; 31 accepted SELECT statements in `transform.sql` parse, plus three
`other` statements and the `WITH` body, 35 in all. The 30-statement target
included `transform.sql:34`, which still rejected because it uses `LATERAL
VIEW` (closed in increment 33); the 31 is the target minus that statement plus
the two `identifier format` statements. SELECT true accepts moved from 12,052 to 12,083 and false rejects
from 104 to 73; WITH moved from 260/8 to 261/7; overall true accepts moved from
12,312 to 12,347 and false rejects from 3,960 to 3,925. SELECT parity is 99.41%,
query parity 99.37%, and overall parity 76.28%. The 35 new corpus files bring
the corpus to 439 files and 101 upstream sources. `querySpecification` moved to
tested and `transformClause`, `rowFormat`, `colType`, `colTypeList`,
`propertyList`, `property`, `propertyKey`, `propertyKeyOrStringLit`,
`propertyKeyOrStringLitNoCoalesce`, `propertyValue`, and
`singleStringLitWithoutMarker` moved from missing to tested; `singleStringLit`
is partial. The parser status is 106 tested, 3 implemented, 15 partial, 160
missing, and 1 out-of-scope rule. The lexer moved to 308 tested and 171
implemented; its missing list became empty when increment 75 moved `QUESTION` to tested (increment 28 had
already moved the three shift tokens). The statement SHA-256 did not change.
False accepts remain 0. The gate has 21 FAIL check rows and 14 PASS; the
final `GATE FAIL` line is not a check row.

Increment 33 added the lateral view clause: `LATERAL VIEW [OUTER]
generator(arg, ...) tableAlias [AS column, ...]` after the FROM relations in a
SELECT body and in a transform body. The generator is the written qualified
function call, the table alias is required, and the column aliases are optional;
the table and column names use the identifier-lite form. The AST adds
`SqlLateralView` and a `lateralViews` list on `SqlSelect` and `SqlTransform`;
`LATERAL VIEW` is not a join, and the existing `LATERAL` join and
`SqlLateralRelation` paths are unchanged. The six accepted statements parse:
`identifier-clause.sql:215` and `:216`, `postgreSQL/aggregates_part2.sql:27`,
`sql-udf.sql:293`, `transform.sql:34`, and
`udf/postgreSQL/udf-aggregates_part2.sql:23`. `transform.sql:34` is the
two-lateral-view transform. The `lateral view` first cause fell from 6 to 0.
SELECT true accepts moved from 12,083 to 12,089 and false rejects from 73 to
67; WITH is unchanged at 261/7; overall true accepts moved from 12,347 to
12,353 and false rejects from 3,925 to 3,919. SELECT parity is 99.46%, query
parity 99.41%, and overall parity 76.31%. The six new corpus files bring the
corpus to 445 files and 104 upstream sources. `lateralView` moved from missing
to tested: the parser status is 107 tested, 3 implemented, 15 partial, 159
missing, and 1 out-of-scope rule; select coverage is 67.81% and overall coverage
is 40.80% for `other`. The lexer moved to 310 tested and 169 implemented;
`UNIQUE` and `VIEWS` moved because the new test source contains `unique2` and
`lateralViews`. The statement SHA-256 did not change. False accepts remain 0.
The gate has 21 FAIL check rows and 14 PASS.

Increment 34 added the `TABLESAMPLE` relation clause and its pipe right side:
`TABLESAMPLE [(SYSTEM | BERNOULLI)] (PERCENT | ROWS | BUCKET n OUT OF n |
bytes) [REPEATABLE (seed)]` on a table, subquery, or parenthesised relation.
The builder's checks run at parse time: a method is required, `SYSTEM` rejects
`REPEATABLE` and the `ROWS`/`BUCKET`/byte methods, the fraction is on [0, 1],
and the bucket `ON` and byte-length forms are rejected. The `TABLESAMPLE (`
lookahead commits to the sample, so a malformed method cannot become a table
alias with a column list. The AST adds `SqlSample` with the sealed
`SqlSamplePercent`/`SqlSampleRows`/`SqlSampleBucket`/`SqlSampleBytes` methods,
`SqlSampledRelation` for a sampled relation, and `SqlPipeSample` for the pipe
form. The eight `tablesample` statements parse; `pipe-operators.sql:169` also
clears as a secondary effect, so the SELECT gain is 9. SELECT true accepts
moved from 12,089 to 12,098 and false rejects from 67 to 58; WITH is unchanged
at 261/7; overall true accepts moved from 12,353 to 12,362 and false rejects
from 3,919 to 3,910. SELECT parity is 99.53%, query parity 99.49%, and overall
parity 76.37%. The 8 new corpus files bring the corpus to 453 files and 104
upstream sources. `sample` and `sampleMethod` moved from missing to tested and
`operatorPipeRightSide` moved from 10 to 11 of 13: the parser status is 109
tested, 3 implemented, 15 partial, 157 missing, and 1 out-of-scope rule. The
lexer moved to 316 tested and 163 implemented; `BERNOULLI`, `BUCKET`,
`REPEATABLE`, `SYSTEM`, `TABLESAMPLE`, and `TARGET` moved from the sample
tests. The statement SHA-256 did not change. False accepts remain 0. The gate
has 21 FAIL check rows and 14 PASS.

Increment 35 added the FROM-first query form: `fromStatement` is a query
primary whose FROM is the first keyword. Each body is a transform clause with
an optional WHERE or a select clause with lateral views, WHERE, GROUP BY,
HAVING, and WINDOW, followed by its own ORDER BY/LIMIT/OFFSET. The AST adds
`SqlFromStatement(from, lateralViews, bodies)` with `SqlFromSelectBody` and
`SqlFromTransformBody`; both bodies have `from == null` because the FROM is at
the statement level. A bare `FROM t` has no body and a pipe can consume it. The
implicit table alias stops at `SELECT`, `MAP`, and `REDUCE`, and a bare
select-item alias named `select` is rejected, so multiple bodies parse.
Of the 21 accepted FROM statements, 20 parse; `transform.sql:49` still rejects
because its inner subquery contains query-level `CLUSTER BY`, which is out of
scope (closed in increment 36). The one rejected statement, `pipe-operators.sql:36` (`from t |> from
t`), stays rejected, and an ordinary `SELECT ... FROM ...` or a pipe over a
table keeps its AST. The WITH statement at `pipe-operators.sql:271` also
clears. WITH moved from 261/7 to 262/6; the `other` class moved from 3/482 to
23/462; SELECT is unchanged at 12,098/58. Overall true accepts moved from
12,362 to 12,383 and false rejects from 3,910 to 3,889. SELECT parity is 99.53%,
query parity 99.49%, and overall parity 76.49%. The 21 new corpus files bring
the corpus to 474 files and 105 upstream sources; `subquery/subquery-in-from.sql`
is the new source. `queryPrimary` moved from partial to tested and
`fromStatement` and `fromStatementBody` moved from missing to tested: the
parser status is 112 tested, 3 implemented, 14 partial, 155 missing, and 1
out-of-scope rule. The lexer is unchanged at 316 tested and 163 implemented.
The statement SHA-256 did not change. False accepts remain 0. The gate has 21
FAIL check rows and 14 PASS.

Increment 36 added the query-level `CLUSTER BY`, `DISTRIBUTE BY`, and `SORT BY`
clauses to `queryOrganization`, in the grammar order, including the pipe right
side and the FROM-statement bodies. The builder's combination matrix runs at
parse time: `ORDER BY` with `CLUSTER`/`DISTRIBUTE`/`SORT` rejects, `CLUSTER BY`
with `DISTRIBUTE`/`SORT` rejects, and `DISTRIBUTE BY ... SORT BY ...` is
allowed. A pipe group still cannot combine with `LIMIT`/`OFFSET` in the same
pipe, while `LIMIT ... OFFSET` stays valid. The AST adds `clusterBy`,
`distributeBy`, and `sortBy` to `SqlQuery` and the FROM-statement bodies, and
`SqlPipeClusterBy`, `SqlPipeDistributeBy`, and `SqlPipeSortBy` to the pipe; the
last carries an optional `distributeBy` list for a one-position
`DISTRIBUTE BY ... SORT BY ...`. Queries without the clauses keep their AST and
`toString`. The `distribute/sort/cluster by` first cause fell from 6 to 0: the
six accepted SELECT statements parse (`order-by-ordinal.sql:8` and `:27`, and
`pipe-operators.sql:209`, `:210`, `:211`, and `:215`), and `transform.sql:49`
also parses. SELECT true accepts moved from 12,098 to 12,104 and false rejects
from 58 to 52; WITH is unchanged at 262/6; the `other` class moved from 23/462
to 24/461. Overall true accepts moved from 12,383 to 12,390 and false rejects
from 3,889 to 3,882. SELECT parity is 99.58%, query parity 99.54%, and overall
parity 76.54%. The 7 new corpus files bring the corpus to 481 files and 106
upstream sources; `order-by-ordinal.sql` is the new source. The parser status is
unchanged at 112 tested, 3 implemented, 14 partial, 155 missing, and 1
out-of-scope rule because the clauses are optional parts of the already-tested
`queryOrganization`; select coverage stays 71.23% and `other` coverage 42.80%.
The lexer is unchanged at 316 tested and 163 implemented. The statement SHA-256
did not change. False accepts remain 0. The gate has 21 FAIL check rows and 14
PASS.

Increment 37 added the inline-table identifier-lite forms and aliased row
expressions. A table alias, column list, and `USING` column list accept
`IDENTIFIER('...')` with the single-part rule; a row item is a named
expression, so `VALUES ("one", 1 AS one)` and multi-row forms parse and the
aliases are dropped from the row values, matching the builder. A function call
whose name is `IDENTIFIER(expression)` parses; a string-literal name resolves
to a `SqlName`, a non-literal name keeps its source text, and the analyzer
resolves or rejects it. The backticked `` `IDENTIFIER`('abs')(c1) `` variant is
accepted the same way. The narrow eager inline-table evaluation is unchanged.
The `inline table` first cause fell from 10 to 0: the ten accepted statements
parse (six in `identifier-clause.sql`, four in `inline-table.sql`), and
`identifier-clause.sql:22` plus the four WITH forms `:117`, `:118`, `:119`, and
`:132` clear as secondary effects. SELECT true accepts moved from 12,104 to
12,115 and false rejects from 52 to 41; WITH moved from 262/6 to 266/2; the
`other` class is unchanged at 24/461. Overall true accepts moved from 12,390 to
12,405 and false rejects from 3,882 to 3,867. SELECT parity is 99.67%, query
parity 99.66%, and overall parity 76.63%. The 10 new corpus files bring the
corpus to 491 files and 106 upstream sources; both sources already had rows.
The parser status is unchanged at 112 tested, 3 implemented, 14 partial, 155
missing, and 1 out-of-scope rule because the changes are in the already-tested
`inlineTable`, `functionName`, `identifierList`, and `namedExpression` rules.
The lexer moved to 319 tested and 160 implemented; `CURRENT_TIME`,
`CURRENT_TIMESTAMP`, and `SCHEMA` moved from the inline-table test source. The
statement SHA-256 did not change. False accepts remain 0. The gate has 21 FAIL
check rows and 14 PASS.

Increment 38 added the `QUALIFY booleanExpression` clause after the optional
`WINDOW` clause in a select body and a FROM-statement select body. The
condition is the full boolean expression; select aliases and
window/aggregate references stay unresolved for the analyzer. A `QUALIFY` with
no expression is a located rejection. The AST adds `SqlSelect.qualify`
(`SqlExpression?`), null when absent; `toString` appends it only when present.
The `qualify` first cause fell from 7 to 0: the seven accepted statements in
`qualify.sql` (`:1`, `:2`, `:4`, `:5`, `:6`, `:7`, `:8`) parse. SELECT true
accepts moved from 12,115 to 12,122 and false rejects from 41 to 34; WITH is
unchanged at 266/2; the `other` class is unchanged at 24/461. Overall true
accepts moved from 12,405 to 12,412 and false rejects from 3,867 to 3,860.
SELECT parity is 99.73%, query parity 99.72%, and overall parity 76.67%. The 7
new corpus files bring the corpus to 498 files and 107 upstream sources;
`qualify.sql` is the new source. `qualifyClause` moved from missing to tested:
the parser status is 113 tested, 3 implemented, 14 partial, 154 missing, and 1
out-of-scope rule. The lexer is unchanged at 319 tested and 160 implemented.
The statement SHA-256 did not change. False accepts remain 0. The gate has 21
FAIL check rows and 14 PASS.

Increment 39 added the lowercase floating numeric suffixes `d` and `f` on
integer, decimal, and exponent forms. The number token keeps the suffix, the
AST `SqlNumber` keeps the raw text, and the validator detects the suffix
case-insensitively for the range check, so `-3.4028235E39f` still rejects and
the uppercase ranges are unchanged. Lowercase `l`, `s`, `y`, and `bd` stay
identifiers. The `identifier d` first cause fell from 6 to 0: the six accepted
statements parse (four in `sql-compatibility-functions.sql`, two in
`timestamp.sql`), and three named-function-argument statements with `0.5d`
plus `subquery/scalar-subquery/scalar-subquery-select.sql:11` clear as
secondary effects. SELECT true accepts moved from 12,122 to 12,132 and false
rejects from 34 to 24; WITH is unchanged at 266/2; the `other` class is
unchanged at 24/461. Overall true accepts moved from 12,412 to 12,422 and false
rejects from 3,860 to 3,850. SELECT parity is 99.81%, query parity 99.79%, and
overall parity 76.73%. The 6 new corpus files bring the corpus to 504 files and
108 upstream sources; `sql-compatibility-functions.sql` is the new source. The
parser status is unchanged at 113 tested, 3 implemented, 14 partial, 154
missing, and 1 out-of-scope rule. The lexer moved to 320 tested and 159
implemented; `FLOAT` moved because the test source contains `FLOAT(1.23)`. The
statement SHA-256 did not change. False accepts remain 0. The gate has 21 FAIL
check rows and 14 PASS.

Increment 40 made an expression string literal one or more adjacent
`singleStringLit` tokens, matching `stringLit : singleStringLit+`. The literals
concatenate their decoded values; `SqlString.raw` joins the literal raws and
`SqlString.value` joins the decoded values. A single literal keeps its exact
raw text and value, and a comma, operator, or clause word stops the sequence.
Whitespace and comments between literals are skipped: the pinned result for
`postgreSQL/strings.sql:1` accepts the comment and yields one string, so the
parser accepts it too. The `adjacent strings` first cause fell from 5 to 0:
`literals.sql:28`, `:57`, `:61`, and `postgreSQL/strings.sql:0`, `:1` parse.
SELECT true accepts moved from 12,132 to 12,137 and false rejects from 24 to
19; WITH is unchanged at 266/2; the `other` class is unchanged at 24/461.
Overall true accepts moved from 12,422 to 12,427 and false rejects from 3,850 to
3,845. SELECT parity is 99.85%, query parity 99.83%, and overall parity 76.76%.
The 5 new corpus files bring the corpus to 509 files and 108 upstream sources;
`literals.sql` and `postgreSQL/strings.sql` keep their existing rows.
`stringLit` moved from implemented to tested: the parser status is 114 tested, 2
implemented, 14 partial, 154 missing, and 1 out-of-scope rule. The lexer is
unchanged at 320 tested and 159 implemented. The statement SHA-256 did not
change. False accepts remain 0. The gate has 21 FAIL check rows and 14 PASS.

Increment 41 accepted multi-expression function calls and the `all` column.
Spark's `functionArgument` is an `expression`, and `expression` includes the
star forms, so a call takes any number of arguments, each of which may be `*`
or `qualifier.*`. A single star argument keeps `SqlFunctionCall.star` true with
an empty argument list; a star in a comma-separated list is an ordinary
`SqlStar` argument. `selectClause` takes `ALL` as the quantifier unless a comma
follows, where `all` is the first select item. The `unclosed selectItem` first
cause fell from 3 to 0 and `udf` from 2 to 0: `count.sql:3`, `count.sql:4`,
`udf/udf-count.sql:3`, `udf/udf-count.sql:4`, and `group-by-all.sql:3` parse.
Two more labelled accepts clear as direct consequences: `selectExcept.sql:31`
(`concat_ws(',', *)`) and `order-by-all.sql:17` (its outer select list starts
with `SELECT all,`). SELECT true accepts moved from 12,137 to 12,144 and false
rejects from 19 to 12; WITH is unchanged at 266/2; the `other` class is
unchanged at 24/461. Overall true accepts moved from 12,427 to 12,434 and false
rejects from 3,845 to 3,838. SELECT parity is 99.90%, query parity 99.89%, and
overall parity 76.80%. The 5 new corpus files bring the corpus to 514 files and
110 upstream sources; `udf/udf-count.sql` and `group-by-all.sql` are the new
sources. The parser status is unchanged at 114 tested, 2 implemented, 14
partial, 154 missing, and 1 out-of-scope rule. The lexer is unchanged at 320
tested and 159 implemented. The statement SHA-256 did not change. False accepts
remain 0. The gate has 21 FAIL check rows and 14 PASS.

Increment 42 accepted identifier-lite parts in multipart names. `multipartIdentifier`
parts come from `errorCapturingIdentifier`, and `strictIdentifier` includes the
`IDENTIFIER('...')` literal, so every dotted-name position now accepts a bare,
backticked, or identifier-lite part. The literal part keeps the single-part
rule, and a missing close paren is not a part, so a table function such as
`IDENTIFIER('A' || 'BC')` keeps its existing parse. The decoded parts go into
`SqlName`, `SqlTable`, and `SqlColumn`. The `symbol .` first cause fell from 2
to 0: `identifier-clause.sql:126` and `:127` parse as `SqlTable(s.tab)`. Ten
existing accepted identifier-lite references change from a function-call,
table-function, or dereference shape to `SqlColumn`/`SqlTable`:
`identifier-clause.sql:2`, `:5`, `:6`, `:15`, `:118`, `:119`, `:122`, `:125`,
`:177`, and `:235`. No ordinary multipart name changes; an AST diff over the
12,436 baseline `Success` statements found changes only in those ten. SELECT
true accepts moved from 12,144 to 12,146 and false rejects from 12 to 10; WITH
is unchanged at 266/2; the `other` class is unchanged at 24/461. Overall true
accepts moved from 12,434 to 12,436 and false rejects from 3,838 to 3,836.
SELECT parity is 99.92%, query parity 99.91%, and overall parity 76.81%. The 2
new corpus files bring the corpus to 516 files and 110 upstream sources;
`identifier-clause.sql` keeps its existing row. The parser status is unchanged
at 114 tested, 2 implemented, 14 partial, 154 missing, and 1 out-of-scope rule.
The lexer is unchanged at 320 tested and 159 implemented. The statement SHA-256
did not change. False accepts remain 0. The gate has 21 FAIL check rows and 14
PASS.

Increment 43 accepted `expr [NOT] IN (*)`. Spark's IN list is a comma-separated
`expression` list and `expression` includes the star forms, so a star is a
legal sole item. `SqlIn.values` carries the existing `SqlStar` node, so the
wildcard is explicit and no column or literal is invented. The star must be the
sole item and the close paren must be a real token: `IN ()`, `IN (*, 1)`, and
`LIKE ANY (*)` stay rejected, and a plain list or the subquery form keeps its
current `SqlIn`/`SqlInSubquery` shape. The `predicate` first cause fell from 2
to 0: `selectExcept.sql:35` and `:39` parse. SELECT true accepts moved from
12,146 to 12,148 and false rejects from 10 to 8; WITH is unchanged at 266/2;
the `other` class is unchanged at 24/461. Overall true accepts moved from 12,436
to 12,438 and false rejects from 3,836 to 3,834. SELECT parity is 99.94%, query
parity 99.92%, and overall parity 76.83%. The 2 new corpus files bring the
corpus to 518 files and 110 upstream sources; `selectExcept.sql` keeps its
existing row. The parser status is unchanged at 114 tested, 2 implemented, 14
partial, 154 missing, and 1 out-of-scope rule. The lexer is unchanged at 320
tested and 159 implemented. The statement SHA-256 did not change. False accepts
remain 0. The gate has 21 FAIL check rows and 14 PASS.

Increment 44 parsed five of the six remaining single-statement SELECT causes.
The forms are independent. An identifier-lite table-function name accepts
`IDENTIFIER(expression)(args)` when the ordinary one-argument table function
fails and another `(` follows; its name is the written expression source text.
An `AS` alias accepts an `identifierName`, so `AS IDENTIFIER('col1')` is the
alias `col1`. The pipe `AGGREGATE group by` form parses `group` with the bare
alias `by`, because `by` is a non-reserved word and the grouping list is
optional in the grammar; this matches the pinned analysis error. The pipe SELECT
right side accepts repeated `WINDOW` clauses and lowers all of them in source
order; the builder rejects the second at analysis. A parenthesized `(*)` lowers
to `SqlStar`. The sixth cause, `identifier-clause.sql:1`, is a Hive variable
template (`SET hivevar:colname = 'c'` then `${colname}`) that Spark substitutes
before parsing; it is a session feature, not a parser form, so it is recorded as
a known gap. SELECT true accepts moved from 12,148 to 12,153 and false rejects
from 8 to 3 (the subquery 2 and the hivevar template); WITH is unchanged at
266/2; the `other` class is unchanged at 24/461. Overall true accepts moved from
12,438 to 12,443 and false rejects from 3,834 to 3,829. SELECT parity is 99.98%,
query parity 99.96%, and overall parity 76.86%. The 5 new corpus files bring the
corpus to 523 files and 110 upstream sources; `identifier-clause.sql`,
`pipe-operators.sql`, and `selectExcept.sql` keep their existing rows. No
already-accepted statement changed its AST: a diff over the 12,440 baseline
`Success` statements found 0 changes. The parser status is unchanged at 114
tested, 2 implemented, 14 partial, 154 missing, and 1 out-of-scope rule. The
lexer is unchanged at 320 tested and 159 implemented. The statement SHA-256 did
not change. False accepts remain 0. The gate has 21 FAIL check rows and 14 PASS.

Increment 45 parsed a parenthesized relation whose first relation is an aliased
subquery, `((SELECT ...) ss1 JOIN ...) j`. The subquery-relation branch now
requires a real close paren; when the alias follows the subquery inside the
outer parentheses, that branch fails and the parenthesized-relation branch
parses the join and the outer alias. The two statements are
`postgreSQL/join.sql:180` and `udf/postgreSQL/udf-join.sql:178`; their ASTs are
`SqlAliasedRelation(SqlJoin(inner, SqlSubquery(... AS ss1), SqlTable(... AS
i4), ON ...) AS j)` followed by a `SqlLateralRelation(SqlSubquery(... AS
ss2(y)))`. The `subquery` first cause fell from 2 to 0. SELECT true accepts
moved from 12,153 to 12,155 and false rejects from 3 to 1 (the blocked Hive
variable template); WITH is unchanged at 266/2; the `other` class is unchanged
at 24/461. Overall true accepts moved from 12,443 to 12,445 and false rejects
from 3,829 to 3,827. SELECT parity is 99.99%, query parity 99.98%, and overall
parity 76.87%. The 2 new corpus files bring the corpus to 525 files and 112
upstream sources; `postgreSQL/join.sql` and `udf/postgreSQL/udf-join.sql` are
the new sources. No existing subquery shape changed: an AST diff over the 12,445
baseline `Success` statements found 0 changes. The parser status is unchanged at
114 tested, 2 implemented, 14 partial, 154 missing, and 1 out-of-scope rule. The
lexer is unchanged at 320 tested and 159 implemented. The statement SHA-256 did
not change. False accepts remain 0. The gate has 21 FAIL check rows and 14 PASS.

Increment 46 started the DDL class with the `CREATE TABLE`/`CREATE VIEW`
foundation. The subset is `CREATE TABLE [IF NOT EXISTS] name [(column type
[NOT NULL] [COMMENT '...'], ...)] [USING provider] [COMMENT '...'] [LOCATION
'...'] [TBLPROPERTIES (...)] [AS? query]` and `CREATE [OR REPLACE] [GLOBAL]
[TEMPORARY] VIEW [IF NOT EXISTS] name [(name [COMMENT '...'], ...)] [COMMENT
'...'] AS query`. The table name and provider reuse the multipart name parser;
the column type reuses the existing `dataType` parser; the table-column rule
rejects the `! NULL` spelling that the parser suite rejects. The AST adds
`SqlCreateTable` and `SqlCreateView` under `SqlDdl`, carried on the new
`SqlParsed.ddl` field; the document parser tries the DDL subset and then the
query, so the query path and AST are unchanged. The subset accepts 878 of the
2,079 labelled DDL statements (563 views, 315 tables) and all 24 Spark DDL
rejects stay rejected. The remaining 1,177 DDL false rejects were 761 `DROP`,
193 `CREATE FUNCTION`, 72 `ALTER`, 101 `CREATE VIEW`/`CREATE TEMP`, 26 `CREATE
SCHEMA`/`DATABASE`, and 12 `CREATE TABLE` statements; increments 48 and 49 later
reduced this set. The DDL parity was 43.39%. Overall true
accepts moved from 12,445 to 13,323 and false rejects from 3,827 to 2,949;
overall parity is 82.17%. The 10 corpus files are a representative sample of the
subset forms, not all 878 accepted statements; they bring the corpus to 535
files and 119 upstream sources. The parser matrix moved five rules to tested
(`commentSpec`, `locationSpec`, `tableProvider`, `identifierComment`,
`identifierCommentList`) and marked three `statement` alternatives implemented;
the summary is 119 tested, 2 implemented, 14 partial, 149 missing, and 1
out-of-scope. The lexer moved `TBLPROPERTIES` to tested from the DDL test and
corpus sources, so it is 321 tested and 158 implemented. The statement SHA-256
did not change. False accepts remain 0. The gate has 21 FAIL check rows and 14
PASS.

Increment 47 extended the DDL subset with the storage clause group: `OPTIONS
(...)`, `PARTITIONED BY (...)`, and `CLUSTERED BY (...) [SORTED BY (...)] INTO n
BUCKETS`, in the order `USING`, `OPTIONS`, `PARTITIONED`, `CLUSTERED`, `COMMENT`,
`LOCATION`, `TBLPROPERTIES`, `AS`. A partition field is a typed column (`val
string`) or an identity name (`c`); the bucket list uses bare identifiers and
the optional sort direction. The AST adds `SqlCreateTable.options`,
`SqlCreateTable.partitionBy` (`SqlPartitionColumn` or `SqlPartitionTransform`),
and `SqlCreateTable.bucketSpec` (`SqlBucketSpec` with `SqlBucketSort` keys). The
group is 12 statements: `charvarchar.sql:35`, `describe-part-after-analyze.sql:0`,
`describe.sql:0`, `describe.sql:58`, `explain.sql:4`, `show-create-table.sql:3`,
`:6`, `:12`, `:15`, `show-tables.sql:2`, `show_columns.sql:3`, and
`timestamp-ntz.sql:29`. DDL true accepts moved from 878 to 890 and false rejects
from 1,177 to 1,165; overall true accepts 13,323 -> 13,335 and false rejects
2,949 -> 2,937. DDL parity is 43.96% and overall parity 82.25%. The 878 earlier
DDL statements keep their values; `SqlCreateTable` gained three fields, so its
`toString` includes the empty defaults. No query AST changed. The 7 corpus
files are a representative sample of the 12; they bring the corpus to 542 files
and 122 upstream sources. The parser matrix is 123 tested, 2 implemented, 16
partial, 143 missing, and 1 out-of-scope; `bucketSpec`, `partitionFieldList`,
`orderedIdentifier`, and `orderedIdentifierList` moved to tested, while
`partitionField` and `transform` are partial. The lexer moved `BUCKETS`,
`CLUSTERED`, and `PARTITIONED` to tested, so it is 324 tested and 155
implemented. The statement SHA-256 did not change. False accepts remain 0. The
gate has 21 FAIL check rows and 14 PASS.

Increment 48 added the complete DROP family: `DROP TABLE [IF EXISTS] name
[PURGE]`, `DROP VIEW [IF EXISTS] name`, `DROP [TEMPORARY] FUNCTION [IF EXISTS]
name`, `DROP SCHEMA|DATABASE [IF EXISTS] name [CASCADE|RESTRICT]`, and `DROP
TEMPORARY VARIABLE|VAR [IF EXISTS] name`. The object name is an
`IDENTIFIER(expression)` reference or a multipart name; a string literal splits
on dots and a non-literal expression keeps its source text. A temporary function
name is rejected when it is dotted. The AST adds `SqlDrop` with the object kind,
name, `IF EXISTS`, `PURGE`, `TEMPORARY`, and the `CASCADE`/`RESTRICT` choice.
All 761 DROP rejects parse: 355 table, 166 view, 165 function, 48 variable, 16
schema, 10 database, and 1 `VAR`. DDL true accepts moved from 890 to 1,651 and
false rejects from 1,165 to 404; overall true accepts 13,335 -> 14,096 and false
rejects 2,937 -> 2,176. DDL parity is 80.57% and overall parity 86.85%. The 404
remaining DDL rejects are 196 `CREATE FUNCTION`, 98 `CREATE VIEW`/`CREATE TEMP`,
72 `ALTER`, 26 `CREATE SCHEMA`/`DATABASE`, and 12 `CREATE TABLE`. The
documentation correction: the accepted order is `COMMENT` before `LOCATION`; the
reverse is not accepted, and the free-order `createTableClauses*` loop is not
implemented. The old "row-format, stored-as, external, replace-table" remainder
text was unsupported by the oracle and is replaced with the measured
composition. The 10 corpus files are one per DROP sub-form; they bring the
corpus to 552 files and 126 upstream sources. The parser matrix is 125 tested, 2
implemented, 17 partial, 140 missing, and 1 out-of-scope; `statement` has 8
implemented alternatives, `variable` and `identifierReference` are tested, and
`namespace` is partial. The lexer moved `CASCADE`, `DATABASE`, `GLOBAL`, `PURGE`,
`RESTRICT`, and `VARIABLE` to tested, so it is 330 tested and 149 implemented.
No query or earlier DDL AST changed. The statement SHA-256 did not change. False
accepts remain 0. The gate has 21 FAIL check rows and 14 PASS.

Increment 49 added the query-backed `CREATE VIEW` variants. The view flags are
`(GLOBAL? TEMPORARY)?`, so `GLOBAL` requires `TEMPORARY`; `TEMP` and `TEMPORARY`
both parse, and `CREATE GLOBAL VIEW` rejects. The view name is the identifier-lite
or multipart name; a temporary view name is unqualified. The clauses before `AS`
are accepted in any order: `COMMENT`, `WITH SCHEMA (BINDING | COMPENSATION |
EVOLUTION | TYPE EVOLUTION)`, `DEFAULT COLLATION name`, and `TBLPROPERTIES`.
`SqlCreateView` adds `schemaMode`, `collation`, and `properties`. 86 of the 87
query-backed view variants parse; the 10 datasource temporary views
(`CREATE TEMPORARY VIEW name USING provider [OPTIONS ...]`) stay out, and 2
query blockers remain: `datetime-formatting.sql:0` (timestamp literal) and
`identifier-clause.sql:107` (inline table `AS (column)` without a table alias, a
query grammar gap). Four statements in `view-schema-binding-config.sql` (indices
2-5) run with `spark.sql.legacy.viewSchemaBindingMode=false` and are excluded as
config variants, so the labelled denominator is 16,540. DDL true accepts moved
from 1,651 to 1,737 and false rejects from 404 to 318; overall true accepts
14,096 -> 14,182 and false rejects 2,176 -> 2,090. DDL parity is 84.67% and
overall parity 87.36%. The 318 remaining DDL rejects are 196 `CREATE FUNCTION`,
12 `CREATE VIEW`/`CREATE TEMP`, 72 `ALTER`, 26 `CREATE SCHEMA`/`DATABASE`, and
12 `CREATE TABLE`. The documentation cleanup: `README.md` no longer says all
other DDL is unsupported, the foundation heading covers CREATE and DROP, and the
increment-46 history no longer lists row-format/stored-as/external/replace-table
as the remaining DDL forms. The 9 new corpus files cover the view sub-forms; they
bring the corpus to 561 files and 131 upstream sources. The parser matrix is 127
tested, 2 implemented, 17 partial, 138 missing, and 1 out-of-scope;
`schemaBinding` and `collationSpec` moved to tested. The lexer moved `BINDING`,
`COMPENSATION`, and `EVOLUTION` to tested, so it is 333 tested and 146
implemented. No query or earlier DDL AST changed. The statement SHA-256 did not
change. False accepts remain 0. The gate has 21 FAIL check rows and 14 PASS.

Increment 51 added the `ALTER` family. `ALTER TABLE` covers rename table,
rename column, `ALTER|CHANGE COLUMN` actions (`TYPE`, `COMMENT`, `AFTER`,
`FIRST`, `SET NOT NULL`, `DROP NOT NULL`), add and drop columns, table
properties, serde properties, add and rename partitions, and partition or table
`SET LOCATION`. `ALTER VIEW` covers an `AS? query` body, `WITH SCHEMA`, and set
or unset table properties. `ALTER SCHEMA|DATABASE` covers set or unset
properties, `SET LOCATION`, and `DEFAULT COLLATION`. The AST adds
`SqlAlterTable`, `SqlAlterView`, and `SqlAlterSchema` with operation classes;
the object and operand names are the identifier-lite or multipart names. All 72
ALTER false rejects parse: 55 table, 14 view, and 3 schema statements. DDL true
accepts moved from 1,933 to 2,005 and false rejects from 122 to 50; overall true
accepts 14,378 -> 14,450 and false rejects 1,894 -> 1,822. DDL parity is 97.59%
and overall parity 88.98%. The 20 new corpus files cover the sub-forms; they
bring the corpus to 590 files and 135 upstream sources. The parser matrix is 144
tested, 2 implemented, 19 partial, 119 missing, and 1 out-of-scope;
`alterColumnSpecList`, `alterColumnSpec`, `colPosition`, `partitionSpec`,
`partitionSpecLocation`, and `partitionVal` moved to tested, `alterColumnAction`
moved to 4 of 6 partial, and `statement` has 13 implemented alternatives. The
lexer moved `DBPROPERTIES`, `PARTITIONS`, `RENAME`, `SECURITY`, and `UNSET` to
tested, so it is 344 tested and 135 implemented. No query or earlier DDL AST
changed. The statement SHA-256 did not change. False accepts remain 0. The gate
has 21 FAIL check rows and 14 PASS.

Increment 50 added the `CREATE FUNCTION` family: the `AS 'class'` form with
`USING` resources, and the SQL UDF form with parameters (`NOT NULL`, `DEFAULT`,
`COMMENT`), `RETURNS dataType` or `RETURNS TABLE [(colTypeList)]`, the eight
routine characteristics, and a `RETURN` query or expression. `SqlCreateFunction`
carries the name, `OR REPLACE`, `TEMPORARY`, `IF NOT EXISTS`, the class name,
resources, parameters, return clause, characteristics, and body. A dotted
temporary function name rejects. All 196 `CREATE FUNCTION` false rejects parse:
6 `AS 'class'` and 190 SQL UDFs, including 5 `RETURNS TABLE` statements with no
column list (the schema is inferred). DDL true accepts moved from 1,737 to 1,933
and false rejects from 318 to 122; overall true accepts 14,182 -> 14,378 and
false rejects 2,090 -> 1,894. DDL parity is 94.12% and overall parity 88.55%.
The 9 new corpus files cover the function sub-forms; they bring the corpus to
570 files and 133 upstream sources. The parser matrix is 138 tested, 2
implemented, 18 partial, 126 missing, and 1 out-of-scope; `resource`,
`defaultExpression`, `colDefinitionList`, `colDefinition`,
`routineCharacteristics`, `routineLanguage`, `specificName`, `deterministic`,
`sqlDataAccess`, `nullCall`, and `rightsClause` moved to tested, and
`colDefinitionOption` moved to 3 of 5 partial. The lexer moved `CALLED`,
`DEFINER`, `INVOKER`, `LANGUAGE`, `READS`, and `RETURNS` to tested, so it is 339
tested and 140 implemented. No query or earlier DDL AST changed. The statement
SHA-256 did not change. False accepts remain 0. The gate has 21 FAIL check rows
and 14 PASS.

Increment 52 added the `CREATE SCHEMA`/`DATABASE` family.
`CREATE SCHEMA|DATABASE [IF NOT EXISTS] name` takes the multipart or
identifier-lite name and the grammar's repeated clause group: `COMMENT '...'`,
`LOCATION '...'`, `DEFAULT COLLATION name`, and
`WITH (DBPROPERTIES | PROPERTIES) (...)`. All 26 namespace false rejects parse:
21 plain, 3 `IF NOT EXISTS`, 1 `DEFAULT COLLATION`, and 1 identifier-lite name.
`SqlCreateSchema` carries the name, the `SqlNamespaceKind` (`schema` or
`database`), `IF NOT EXISTS`, comment, location, collation, and properties.
`SqlAlterSchema` gains the same namespace kind; the three earlier `ALTER SCHEMA`
ASTs change only by that field. DDL true accepts moved from 2,005 to 2,031 and
false rejects from 50 to 24; overall true accepts 14,450 -> 14,476 and false
rejects 1,822 -> 1,796. DDL parity is 98.84% and overall parity 89.14%. The 24
remaining DDL rejects are 12 `CREATE VIEW`/`CREATE TEMP` and 12 `CREATE TABLE`.
The 6 new corpus files cover the sub-forms; they bring the corpus to 596 files
and 136 upstream sources. The parser matrix is unchanged at 144 tested, 2
implemented, 19 partial, 119 missing, and 1 out-of-scope; `statement` has 14
implemented alternatives. The lexer moved `NAMESPACE` to tested through the
`SqlNamespaceKind` substring, so it is 345 tested and 134 implemented. No query
or earlier DDL AST changed beyond the `SqlAlterSchema` field. The statement
SHA-256 did not change. False accepts remain 0. The gate has 21 FAIL check rows
and 14 PASS.

Increment 53 added the datasource temporary view:
`CREATE [OR REPLACE] [GLOBAL] TEMPORARY VIEW name [(colTypeList)]
USING provider [OPTIONS (...)]`. It has no `AS` body and no `IF NOT EXISTS`;
`TEMPORARY` (or `TEMP`) is required, `GLOBAL` requires it, the columns are the
shared `colTypeList`, the provider is a multipart name, and `OPTIONS` is the
shared property list. `SqlCreateTempView` carries the name, `OR REPLACE`,
`GLOBAL`, the typed columns, the provider, and the options. All 10 datasource
temporary view false rejects parse: 6 with `OR REPLACE`, 9 with a column type
list, 1 with `OPTIONS` and a dotted provider; the providers are 8 `parquet`,
1 `json`, and 1 dotted class name. DDL true accepts moved from 2,031 to 2,041
and false rejects from 24 to 14; overall true accepts 14,476 -> 14,486 and false
rejects 1,796 -> 1,786. DDL parity is 99.33% and overall parity 89.20%. The 14
remaining DDL rejects are 2 query-blocked `CREATE VIEW`/`CREATE TEMP` and 12
`CREATE TABLE`. The 4 new corpus files cover the sub-forms; they bring the
corpus to 600 files and 136 upstream sources. The parser matrix summary is
unchanged at 144 tested, 2 implemented, 19 partial, 119 missing, and 1
out-of-scope; `statement` has 15 implemented alternatives. The lexer is
unchanged at 345 tested and 134 implemented. No query or earlier DDL AST
changed: a probe over the 14,494 statements the `924745e` parser accepted found
0 AST differences and 0 removals; the 10 new successes are all
`SqlCreateTempView`. The statement SHA-256 did not change. False accepts remain
0. The gate has 21 FAIL check rows and 14 PASS.

Increment 54 finished the `CREATE TABLE` remainder. The table name is the
identifier-lite or multipart name; a table column takes `NOT NULL`,
`DEFAULT expression`, and `COMMENT` in any order (the string-type `COLLATE` was
already part of the type); the table clauses add `DEFAULT COLLATION name`
between `COMMENT` and `LOCATION`; `CREATE TABLE name LIKE source` carries
`USING`, `LOCATION`, and `TBLPROPERTIES`. `SqlCreateTable` adds `collation`,
`SqlColumnDefinition` adds `defaultExpression`, and `SqlCreateTableLike` is new.
The block-comment gap is fixed by consuming the trivia between a column name and
its type before the type validator. 11 of the 12 table false rejects parse:
1 LIKE, 3 column `DEFAULT`, 1 column `COLLATE` with the table `DEFAULT
COLLATION`, 5 identifier-lite table names, and 1 block-comment column.
`identifier-clause.sql:109` stays a false reject because its `AS` query hits the
inline-table `AS (column)` gap. DDL true accepts moved from 2,041 to 2,052 and
false rejects from 14 to 3; overall true accepts 14,486 -> 14,497 and false
rejects 1,786 -> 1,775. DDL parity is 99.86% and overall parity 89.27%. The 3
remaining DDL rejects are the 2 view blockers and the 1 query-blocked table. The
5 new corpus files cover the sub-forms; they bring the corpus to 605 files and
136 upstream sources. The parser matrix summary is unchanged at 144 tested, 2
implemented, 19 partial, 119 missing, and 1 out-of-scope; `statement` has 16
implemented alternatives. The lexer is unchanged at 345 tested and 134
implemented. No query or earlier DDL AST changed: a probe over the 14,504
statements the `26dd938` parser accepted found 0 AST differences and 0 removals;
the 11 new successes are 10 `SqlCreateTable` and 1 `SqlCreateTableLike`. The
statement SHA-256 did not change. False accepts remain 0. The gate has 21 FAIL
check rows and 14 PASS.

Increment 55 fixed the two query-grammar gaps behind the last 3 DDL false
rejects. The timestamp literal accepts the `UTC`/`GMT` numeric offsets
(`UTC+080000`, `GMT+08:00:00`); the value is validated as the equivalent bare
offset and the original text stays in the AST, so the named-zone literals keep
their AST. The inline table accepts `AS (col, ...)` with no table name as
`columnAliases` on `SqlInlineTable` and `SqlInlineTableQuery`; the existing
`AS tableAlias` and `AS tableAlias(col, ...)` shapes are unchanged. All 3
statements parse: `datetime-formatting.sql:0`, `identifier-clause.sql:107`, and
`identifier-clause.sql:109`. DDL true accepts moved from 2,052 to 2,055 and
false rejects from 3 to 0; overall true accepts 14,497 -> 14,500 and false
rejects 1,775 -> 1,772. DDL parity is 100.00% and overall parity 89.29%. The DDL
class is complete at 2,055 true accepts and 20 true rejects. The Hive variable
template (`identifier-clause.sql:1`) stays the only SELECT false reject and is
untouched. The 2 new corpus files cover the gaps; they bring the corpus to 607
files and 137 upstream sources. The parser matrix summary is unchanged; no
per-rule count moves. The lexer is unchanged at 345 tested and 134 implemented.
No earlier AST changed: a probe over the 14,515 statements the `2ebeee6` parser
accepted found 0 AST differences and 0 removals; the 3 new successes are the 3
statements. The statement SHA-256 did not change. False accepts remain 0. The
gate has 19 FAIL check rows and 16 PASS: the DDL acceptance-parity and DDL
false-reject rows moved from FAIL to PASS, so the count is no longer the
baseline 21/14.

Increment 56 added the single-insert DML family:
`[WITH ctes] INSERT INTO|OVERWRITE [TABLE] name [PARTITION (...)]`
`[IF NOT EXISTS] [(BY NAME) | (column, ...)] (VALUES ... | query)`. The target
name is the identifier-lite or multipart name; the source query reuses the
query grammar, including `VALUES` and a CTE prefix after the target. `SqlInsert`
carries the INTO/OVERWRITE flag, target, partition spec, column list,
`IF NOT EXISTS`, `BY NAME`, the CTE prefix, and the source query;
`SqlParsed.dml` carries it. The timestamp special values `today`, `tomorrow`,
and `yesterday` accept a trailing zone, which two INSERT statements use. All 866
single-insert false rejects parse: 862 `INSERT` and 4 `WITH ... INSERT`. DML
true accepts moved from 0 to 866 and false rejects from 869 to 3; overall true
accepts 14,500 -> 15,366 and false rejects 1,772 -> 906. DML parity is 99.65%
and overall parity 94.52%. The 3 remaining DML rejects are `DELETE`, `UPDATE`,
and `MERGE`; the 2 WITH false rejects are the multi-insert statements. The 5 new
corpus files cover the sub-forms; they bring the corpus to 612 files and 139
upstream sources. The parser matrix is 144 tested, 2 implemented, 21 partial,
117 missing, and 1 out-of-scope; `statement` has 17 implemented alternatives,
`insertInto` is 2 of 6 partial, and `dmlStatementNoWith` is 1 of 5 partial. The
lexer moved `OVERWRITE` to tested, so it is 346 tested and 133 implemented. No
query or DDL AST changed: a probe over the 14,518 statements the `ad2f6ff`
parser accepted found 0 AST differences and 0 removals; the 933 new successes
are 866 labelled DML accepts and 67 unlabelled scripting statements. The
statement SHA-256 did not change. False accepts remain 0. The gate remains 19
FAIL check rows / 16 PASS.

Increment 57 added the `DESCRIBE`/`DESC` and `SHOW` metadata family. All 154
`DESC`-prefixed other-class statements and 161 of the 166 describe-class
statements parse; the 5 blocked forms are `DESCRIBE SCHEMA` (three), `SHOW
CURRENT SCHEMA`, and `SHOW PARTITIONS`, which are separate grammar
alternatives. Describe true accepts moved 0 -> 161 and false rejects 166 -> 5;
other true accepts 24 -> 178 and false rejects 461 -> 307. Overall true accepts
15,366 -> 15,681, false rejects 906 -> 591, and overall parity 94.52% ->
96.43%. False accepts remain 0. The 12 new corpus files cover each sub-form and
bring the corpus to 624 files and 141 upstream sources. The parser matrix is
146 tested, 2 implemented, 21 partial, 115 missing, and 1 out-of-scope;
`statement` has 26 implemented alternatives and `describeFuncName` (7 of 7) and
`describeColName` (1 of 1) moved from missing to tested. The lexer is 347
tested and 132 implemented. No query, DDL, or DML AST changed; the statement
SHA-256 did not change. The gate remains 19 FAIL check rows / 16 PASS.

Increment 58 added the `SET` family. All 273 SET false rejects parse and the 8
Spark rejects stay rejected. SET true accepts moved 0 -> 273, false rejects
273 -> 0, and SET parity 2.85% -> 100.00%. Overall true accepts 15,681 ->
15,954, false rejects 591 -> 318, and overall parity 96.43% -> 98.08%. False
accepts remain 0. The 10 new corpus files cover each sub-form and bring the
corpus to 634 files and 143 upstream sources. The parser matrix is 150 tested,
2 implemented, 22 partial, 110 missing, and 1 out-of-scope;
`setResetStatement` is 6 of 13 partial and `pathElement` (6 of 6), `timezone`
(2 of 2), `assignmentList` (1 of 1), and `assignment` (1 of 1) moved to tested.
The lexer is 351 tested and 128 implemented. No query, DDL, DML, or metadata
AST changed: a probe over the 15,766 statements the `5446249` parser accepted
found 0 AST differences and 0 removals; the 616 new successes are 273 labelled
SET accepts and 343 unlabelled scripting statements. The statement SHA-256 did
not change. The gate is now 17 FAIL check rows / 18 PASS because the SET parity
and SET false-reject rows became PASS.

Increment 59 added the `DECLARE` variable family. All 79 DECLARE false rejects
parse and the 2 Spark rejects stay rejected. Other true accepts moved 178 ->
257, false rejects 307 -> 228; overall true accepts 15,954 -> 16,033, false
rejects 318 -> 239, and overall parity 98.08% -> 98.56%. False accepts remain 0.
The 12 new corpus files cover each sub-form and bring the corpus to 646 files
and 144 upstream sources. The parser matrix is 151 tested, 2 implemented, 22
partial, 109 missing, and 1 out-of-scope; `statement` has 27 implemented
alternatives and `variableDefaultExpression` (1 of 1) moved to tested. The lexer
is 354 tested and 125 implemented. No query, DDL, DML, SET, or metadata AST
changed: a probe over the 16,382 statements the `e28a9bc` parser accepted found
0 AST differences and 0 removals; the 273 new successes are 79 labelled DECLARE
accepts and 194 unlabelled scripting statements. The statement SHA-256 did not
change. The gate remains 17 FAIL check rows / 18 PASS.

Increment 60 added the `USE` family. All 46 USE false rejects parse and the 1
Spark reject stays rejected. Other true accepts moved 257 -> 303, false rejects
228 -> 182; overall true accepts 16,033 -> 16,079, false rejects 239 -> 193, and
overall parity 98.56% -> 98.83%. False accepts remain 0. The 7 new corpus files
cover each sub-form and bring the corpus to 653 files and 144 upstream sources.
The parser matrix is 152 tested, 2 implemented, 21 partial, 109 missing, and 1
out-of-scope; `statement` has 29 implemented alternatives and `namespace` (3 of
3) moved from partial to tested. The lexer is 354 tested and 125 implemented. No
query, DDL, DML, SET, metadata, or DECLARE AST changed: a probe over the 16,655
statements the `31dfca2` parser accepted found 0 AST differences and 0 removals;
the 46 new successes are the labelled USE statements. The statement SHA-256 did
not change. The gate remains 17 FAIL check rows / 18 PASS.

Increment 61 added `EXPLAIN`. All 30 EXPLAIN false rejects parse and there are
no Spark-rejected EXPLAIN statements in the labelled corpus. Other true accepts
moved 303 -> 333, false rejects 182 -> 152; overall true accepts 16,079 ->
16,109, false rejects 193 -> 163, and overall parity 98.83% -> 99.01%. False
accepts remain 0. The 9 new corpus files cover each sub-form and bring the
corpus to 662 files and 145 upstream sources. The parser matrix is 152 tested,
2 implemented, 21 partial, 109 missing, and 1 out-of-scope; `statement` has 30
implemented alternatives. The lexer is 357 tested and 122 implemented. No
query, DDL, DML, SET, metadata, DECLARE, or USE AST changed: a probe over the
16,701 statements the `a37f9e7` parser accepted found 0 AST differences and 0
removals; the 30 new successes are the labelled EXPLAIN statements. The
statement SHA-256 did not change. The gate remains 17 FAIL check rows / 18 PASS.

Increment 62 added `TRUNCATE TABLE`. All 16 TRUNCATE false rejects parse and
there are no Spark-rejected TRUNCATE statements in the labelled corpus. Other
true accepts moved 333 -> 349, false rejects 152 -> 136; overall true accepts
16,109 -> 16,125, false rejects 163 -> 147, and overall parity 99.01% ->
99.11%. False accepts remain 0. The 2 new corpus files cover the plain and
identifier-lite forms and bring the corpus to 664 files and 146 upstream
sources. The parser matrix is 152 tested, 2 implemented, 21 partial, 109
missing, and 1 out-of-scope; `statement` has 31 implemented alternatives. The
lexer is 358 tested and 121 implemented. No query, DDL, DML, SET, metadata,
DECLARE, USE, or EXPLAIN AST changed: a probe over the 16,731 statements the
`15cb7f0` parser accepted found 0 AST differences and 0 removals; the 16 new
successes are the labelled TRUNCATE statements. The statement SHA-256 did not
change. The gate remains 17 FAIL check rows / 18 PASS.

Increment 63 added `RESET`. All 10 RESET false rejects parse and there are no
Spark-rejected RESET statements in the labelled corpus. Other true accepts
moved 349 -> 359, false rejects 136 -> 126; overall true accepts 16,125 ->
16,135, false rejects 147 -> 137, and overall parity 99.11% -> 99.17%. False
accepts remain 0. The 3 new corpus files cover the dotted and lower-case forms
and bring the corpus to 667 files and 146 upstream sources. The parser matrix
is 152 tested, 2 implemented, 21 partial, 109 missing, and 1 out-of-scope;
`setResetStatement` is 7 of 13 partial. The lexer is 359 tested and 120
implemented. No query, DDL, DML, SET, metadata, DECLARE, USE, EXPLAIN, or
TRUNCATE AST changed: a probe over the 16,747 statements the `583b02f` parser
accepted found 0 AST differences and 0 removals; the 10 new successes are the
labelled RESET statements. The statement SHA-256 did not change. The gate
remains 17 FAIL check rows / 18 PASS.

Increment 64 added `ANALYZE TABLE`. All 7 ANALYZE false rejects parse and there
are no Spark-rejected ANALYZE statements in the labelled corpus. Other true
accepts moved 359 -> 366, false rejects 126 -> 119; overall true accepts
16,135 -> 16,142, false rejects 137 -> 130, and overall parity 99.17% ->
99.21%. False accepts remain 0. The 4 new corpus files cover the partition,
`FOR ALL COLUMNS`, and identifier-lite forms and bring the corpus to 671 files
and 146 upstream sources. The parser matrix is 152 tested, 2 implemented, 21
partial, 109 missing, and 1 out-of-scope; `statement` has 32 implemented
alternatives. The lexer is 360 tested and 119 implemented. No query, DDL, DML,
SET, metadata, DECLARE, USE, EXPLAIN, TRUNCATE, or RESET AST changed: a probe
over the 16,757 statements the `b99f0ae` parser accepted found 0 AST differences
and 0 removals; the 7 new successes are the labelled ANALYZE statements. The
statement SHA-256 did not change. The gate remains 17 FAIL check rows / 18 PASS.

Increment 65 finished the DESCRIBE class by adding `describeNamespace`,
`showCurrentNamespace`, and `showPartitions`. All 5 remaining describe-class
false rejects parse; DESCRIBE true accepts moved 161 -> 166 and false rejects
5 -> 0, so DESCRIBE parity is 100.00%. Overall true accepts moved 16,142 ->
16,147, false rejects 130 -> 125, and overall parity 99.21% -> 99.24%. False
accepts remain 0. The 4 new corpus files cover the namespace and partitions
forms and bring the corpus to 675 files and 146 upstream sources. The parser
matrix is 152 tested, 2 implemented, 21 partial, 109 missing, and 1
out-of-scope; `statement` has 35 implemented alternatives. The lexer is 361
tested and 118 implemented. No existing DESCRIBE/SHOW, query, DDL, DML, SET,
DECLARE, USE, EXPLAIN, TRUNCATE, RESET, or ANALYZE AST changed: a probe over the
16,764 statements the `855d740` parser accepted found 0 AST differences and 0
removals; the 5 new successes are the labelled DESCRIBE-class statements. The
statement SHA-256 did not change. The gate is now 15 FAIL check rows / 20 PASS
because the DESCRIBE acceptance-parity and DESCRIBE false-reject rows became
PASS.

Increment 66 added the `COMMENT ON` family with `commentTable` and
`commentNamespace`. All 4 COMMENT false rejects parse; other true accepts moved
366 -> 370 and false rejects 119 -> 115, so other parity is 77.09%. Overall true
accepts moved 16,147 -> 16,151, false rejects 125 -> 121, and overall parity
99.24% -> 99.27%. False accepts remain 0. The 3 new corpus files cover the
table and schema forms and bring the corpus to 678 files and 146 upstream
sources. The parser matrix is 152 tested, 2 implemented, 21 partial, 109
missing, and 1 out-of-scope; `statement` has 37 implemented alternatives. The
lexer is 361 tested and 118 implemented. No existing DESCRIBE/SHOW, query, DDL,
DML, SET, DECLARE, USE, EXPLAIN, TRUNCATE, RESET, ANALYZE, or COMMENT AST
changed: a probe over the 16,769 statements the `ef10930` parser accepted found
0 AST differences and 0 removals; the 4 new successes are the labelled COMMENT
statements. The statement SHA-256 did not change. The gate remains 15 FAIL
check rows / 20 PASS of 35; the COMMENT statements move the other-class
acceptance-parity and false-reject rows without closing them.

Increment 67 finished the DML class by adding `deleteFromTable`, `updateTable`,
and `mergeIntoTable`. All 3 DML false rejects parse; DML true accepts moved
866 -> 869 and false rejects 3 -> 0, so DML parity is 100.00%. Overall true
accepts moved 16,151 -> 16,154, false rejects 121 -> 118, and overall parity
99.27% -> 99.29%. False accepts remain 0. The 3 new corpus files cover the
`DELETE`, `UPDATE`, and `MERGE` forms and bring the corpus to 681 files and 146
upstream sources. The parser matrix is 157 tested, 2 implemented, 21 partial,
104 missing, and 1 out-of-scope; `statement` has 40 implemented alternatives
and `dmlStatementNoWith` 4 of 5. The lexer is 361 tested and 118 implemented. No
existing AST changed: a probe over the 16,773 statements the `88027a7` parser
accepted found 0 AST differences and 0 removals. The probe found 29 new
successes: the 3 labelled DML statements and 26 `UPDATE` statements from
`scripting/randomly_generated_scripts.sql`, a file with no oracle result block,
so they carry no label and do not enter the denominator. The statement SHA-256
did not change. The gate is now 13 FAIL check rows / 22 PASS of 35 because the
DML acceptance-parity and DML false-reject rows became PASS.

Increment 68 added `REFRESH` with `refreshTable`, `refreshFunction`, and
`refreshResource`. All 3 REFRESH false rejects parse; other true accepts moved
370 -> 373 and false rejects 115 -> 112, so other parity is 77.69%. Overall
true accepts moved 16,154 -> 16,157, false rejects 118 -> 115, and overall
parity 99.29% -> 99.30%. False accepts remain 0. The 3 new corpus files cover
the `REFRESH TABLE` and `REFRESH FUNCTION` forms and bring the corpus to 684
files and 146 upstream sources. The parser matrix is 157 tested, 2 implemented,
21 partial, 104 missing, and 1 out-of-scope; `statement` has 43 implemented
alternatives. The lexer is 362 tested and 117 implemented. No existing AST
changed: a probe over the 16,802 statements the `7747435` parser accepted found
0 AST differences and 0 removals; the 3 new successes are the labelled REFRESH
statements. The statement SHA-256 did not change. The gate remains 13 FAIL
check rows / 22 PASS of 35; the other-class parity and false-reject rows moved
without closing.

Increment 69 added `CACHE`, `UNCACHE`, and `CLEAR CACHE` with `cacheTable`,
`uncacheTable`, and `clearCache`. All 3 CACHE/UNCACHE false rejects parse;
other true accepts moved 373 -> 376 and false rejects 112 -> 109, so other
parity is 78.29%. Overall true accepts moved 16,157 -> 16,160, false rejects
115 -> 112, and overall parity 99.30% -> 99.32%. False accepts remain 0. The 3
new corpus files cover the `CACHE TABLE`, `CACHE TABLE ... AS query`, and
`UNCACHE TABLE` forms and bring the corpus to 687 files and 146 upstream
sources. The parser matrix is 157 tested, 2 implemented, 21 partial, 104
missing, and 1 out-of-scope; `statement` has 46 implemented alternatives. The
lexer is 365 tested and 114 implemented; `CLEAR`, `UNCACHE`, and `LAZY` moved to
tested. The committed lexer token lists were regenerated from the matrix, which
also restored `CATALOG`/`CATALOGS` to the tested list. No existing AST changed:
a probe over the 16,805 statements the `ad67947` parser accepted found 0 AST
differences and 0 removals; the 3 new successes are the labelled CACHE/UNCACHE
statements. The statement SHA-256 did not change. The gate remains 13 FAIL
check rows / 22 PASS of 35; the other-class parity and false-reject rows moved
without closing.

Increment 70 added the multi-insert with `multiInsert` and `multiInsertBody`.
Both WITH false rejects parse: WITH true accepts moved 266 -> 268 and false
rejects 2 -> 0, so WITH parity is 100.00%. Overall true accepts moved
16,160 -> 16,162, false rejects 112 -> 110, and overall parity 99.32% ->
99.33%. False accepts remain 0. A bare `INSERT` followed by `INTO` is no
longer read as a relation or select-item alias; the probe found no change to
any existing statement. The 2 new corpus files cover the plain and
`WITH RECURSIVE` forms and bring the corpus to 689 files and 146 upstream
sources. The parser matrix is 159 tested, 2 implemented, 20 partial, 103
missing, and 1 out-of-scope; `statement` has 47 implemented alternatives,
`dmlStatementNoWith` is 5 of 5 tested, and `multiInsertQueryBody` is 1 of 1
tested. The lexer is unchanged at 365 tested and 114 implemented. No existing
AST changed: a probe over the 16,808 statements the `d94ddb6` parser accepted
found 0 AST differences and 0 removals; the 2 new successes are the labelled
multi-insert statements. The statement SHA-256 did not change. The gate is now
11 FAIL check rows / 24 PASS of 35 because the WITH acceptance-parity and WITH
false-reject rows became PASS.

Increment 71 added `REPLACE TABLE` with `replaceTable` and the `replace` flag
on `SqlCreateTable`, and the repair commands with `repair`. All 3 remaining
other-class false rejects parse: other true accepts moved 376 -> 379 and false
rejects 109 -> 106, so other parity is 78.88%. Overall true accepts moved
16,162 -> 16,165, false rejects 110 -> 107, and overall parity 99.33% ->
99.35%. False accepts remain 0. The pinned repair rule has no `PARTITION (...)`
spec, so the shape named in the increment charter (`MSCK REPAIR TABLE name
[PARTITION (...)]`) is not implemented and rejects; the pinned
`(ADD|DROP|SYNC) PARTITIONS` tail is implemented instead. `CREATE OR REPLACE
TABLE` and `ALTER TABLE ... RECOVER PARTITIONS` stay out and reject. The 3 new
corpus files cover the `MSCK REPAIR TABLE`, `REPAIR TABLE`, and `REPLACE TABLE`
forms and bring the corpus to 692 files and 146 upstream sources. The parser
matrix is 160 tested, 2 implemented, 20 partial, 102 missing, and 1
out-of-scope; `statement` has 49 implemented alternatives and
`replaceTableHeader` (1 of 1) moved to tested. The lexer is 367 tested and 112
implemented; `MSCK` and `REPAIR` moved to tested. No existing AST changed: a
probe over the 16,810 statements the `8b59319` parser accepted found 0 AST
differences and 0 removals; the 3 new successes are the labelled statements.
The `replace` flag defaults false and changes no existing `SqlCreateTable`
value. The statement SHA-256 did not change. The gate remains 11 FAIL check
rows / 24 PASS of 35; the other-class parity and false-reject rows moved without
closing.

Increment 72 added `EXECUTE IMMEDIATE` with `executeImmediate`,
`executeImmediateInto`, `executeImmediateUsing`, and
`executeImmediateArguments`, and `SqlExecuteImmediate` with
`SqlExecuteImmediateArgument`. All 106 accept-labelled `EXECUTE IMMEDIATE`
statements parse; the two outer rejects (`INTO (a, b)` and the duplicate
`USING` alias) stay rejected with a located error. Nine reject-labelled blocks
whose `ParseException` names `"objectType" : "EXECUTE IMMEDIATE"` and one
pre-substitution Hive template are measurement exclusions; they leave the
labels, not the split or the SHA-256. Other true accepts moved 379 -> 485 and
false rejects 106 -> 0, so other parity is 100.00%. SELECT loses the excluded
template: labelled 12,368 -> 12,367 and false rejects 1 -> 0, parity 100.00%.
Overall true accepts moved 16,165 -> 16,271 and false rejects 107 -> 0, so
overall parity is 100.00%; false accepts remain 0. The 5 new corpus files
cover the plain, variable, parenthesized `USING`, named `USING`, and `INTO`
forms and bring the corpus to 697 files and 146 upstream sources; the three
increment-71 corpus files now carry their upstream trailing `;`. The parser
matrix is 162 tested, 2 implemented, 20 partial, 100 missing, and 1
out-of-scope; `statement` has 50 implemented alternatives, and
`executeImmediate` (1 of 1) and `executeImmediateUsing` (2 of 2) moved to
tested. The lexer is 369 tested and 110 implemented; `EXECUTE` and `IMMEDIATE`
moved to tested. No existing AST changed: a probe over the 16,813 statements
the `fa9cd56` parser accepted found 0 AST differences and 0 removals; the 106
new parity successes are the accept-labelled `EXECUTE IMMEDIATE` statements
(9 further successes are the excluded inner-execution blocks). The statement
SHA-256 did not change. The gate is now 7 FAIL check rows / 28 PASS of 35: the
SELECT and other parity and false-reject rows became PASS, leaving only the
seven grammar-coverage rows.

Increment 73 added the pinned relation-clause family with
`SqlTemporalClause`, `SqlChangesClause`, `SqlStreamChangesClause`,
`SqlWatermarkClause`, `SqlIdentifiedByClause`, `SqlRelationOptions`, and
`SqlVersion`, plus `SqlStreamRelation`, `SqlChangelogRelation`,
`SqlWatermarkedRelation`, and `SqlIdentifiedByRelation`. `relationPrimary` now
reaches 7 of 7 alternatives, and the matrix credits `streamRelationPrimary`
(4), `temporalClause` (2), `changesClause` (2), `streamChangesClause` (2),
`watermarkClause` (1), `identifiedByClause` (1), `optionsClause` (1),
`version` (2), `tableFunctionCallWithTrailingClauses` (1), and `exceptClause`
(1). The parser matrix is 173 tested, 2 implemented, 19 partial, 90 missing,
and 1 out-of-scope; the other row is 250 rules / 165 tested / 2 implemented /
19 partial / 64 missing. The lexer is 377 tested and 102 implemented; `DELAY`,
`EXCLUSIVE`, `IDENTIFIED`, `INCLUSIVE`, `STREAM`, `SYSTEM_TIME`,
`SYSTEM_VERSION`, and `WATERMARK` moved to tested. No split statement contains
the new forms: the labelled corpus stays 16,530 with 16,271/259, and the
statement SHA-256 is unchanged. The probe over the 16,928 accepted statements
found 0 AST differences and 0 removals, and there are no new accepted
statements. The corpus stays 697 files and 146 sources. The gate remains 7 FAIL
check rows / 28 PASS; the coverage rows are select 80.82%, with 60.00%, ddl
72.00%, dml 79.27%, set 80.82%, describe 80.67%, and other 66.80%.

Increment 74 resolved the relation disambiguation cases that the ordered
alternatives read differently. `FROM values` is the table, `FROM values v` and
`FROM values AS v` are the table with the alias, and `FROM values VERSION AS OF
1`, `FROM values WITH (...)`, `FROM values TABLESAMPLE ...`, and `FROM values
WATERMARK ...` take the clause. `FROM VALUES a` is the table `VALUES` aliased
`a`; `FROM VALUES a, b` is that table followed by `b`; `FROM VALUES a b` is the
inline table `VALUES a` aliased `b`. The inline tables `FROM VALUES (1)`,
`FROM VALUES 1`, and `FROM VALUES 1, 2 AS t(a)` stay inline. The stream branch
falls back on an invalid follow, so `FROM stream VERSION AS OF 1` is the table
`stream` with the temporal, `FROM stream CHANGES FROM VERSION 1` is the
changelog of `stream`, and `FROM stream WATERMARK ...` is the table `stream`
with the watermark. The correct stream forms are preserved: `FROM stream AS s`
is a stream of the table `AS` aliased `s`, `FROM stream t` is a stream of `t`,
and the four `STREAM` shapes and `STREAM t` clauses keep their ASTs.
`version` now uses the expression grammar's `stringLit`, so
`VERSION AS OF 'a' 'b'` is `SqlVersion('ab')` and `VERSION AS OF '1'` stays a
string version; `1.5` and `-1` reject. The lookahead is a single pass and
consumes nothing. The probe over the 16,928 accepted statements found 0 AST
differences, 0 removals, and 0 additions. The labelled corpus, the statement
SHA-256, the parser matrix (173/2/19/90/1), the lexer (377/102/2/1), the gate
(7 FAIL / 28 PASS), and the l0 summary are unchanged. The increment-73
`STREAM CHANGES FROM VERSION 1` rejection became the valid changelog, so that
test now uses the unclosed `STREAM (t` and `STREAM (SELECT 1)` forms; the other
73 tests are unchanged.

Increment 75 closed the with class to 20 of 20 credited rules. It added the
`?`/`:name` parameter markers and the ungated `constant` forms, the gated
`integerValue`/`singleStringLit` positions (`BUCKETS`, the `TABLESAMPLE`
bucket and seed, `VERSION AS OF`, property values, typed literals, and interval
values), `quotedIdentifier` with the default-off `double_quoted_identifiers`
flag, the completed `strictIdentifier`/`simpleStrictIdentifier` alternatives,
and the audited `query : ctes? queryTerm queryOrganization` credit. The parser
flags are configuration with the pinned defaults and no SQL `SET`. The AST adds
`SqlParameterMarker` and sibling marker fields on the bucket, sample, version,
property, typed-literal, and interval nodes; the parameter-free fields and
`toString` are unchanged. The lexer moved `QUESTION` from missing to tested, so
the lexer is 378 tested / 102 implemented / 2 partial / 0 missing. The parser
matrix is 182 tested / 2 implemented / 14 partial / 86 missing / 1
out-of-scope; the with row is 20 of 20 = 100.00%, the first coverage PASS. The
gate is 6 FAIL / 29 PASS; the coverage rows are select 86.99%, with 100.00%,
ddl 76.50%, dml 84.76%, set 86.99%, describe 86.67%, and other 70.40%. The
labelled parity is unchanged at 16,530 / 16,271 / 259 / 0 / 0, the statement
SHA-256 and the 697/146 corpus are unchanged, and the AST probe over the 16,928
accepted statements found 0 differences, 0 removals, and 0 additions. The l0
query class, by-class counts, and structural checks are unchanged; the partial
cause distribution moved inline table 9 -> 10 and `symbol :` 5 -> 4. The suite
has 2318 passing tests and 5 skips.

Increment 76 tightened the parameter and quoted-identifier surfaces. Typed
literals use `singleStringLitWithoutMarker`, so `DATE ?`, `TIMESTAMP ?`, and
`DECIMAL ?` reject while `DATE 'x'` parses. The constant, interval, and
property string positions use the coalescing `stringLitParser`, so
`SELECT 'a' ?`, `SELECT ? 'a'`, `INTERVAL '1' '2' DAY`, and
`WITH (k = 'a' 'b')` parse; the mixed constant is `SqlStringLit`, and the
interval/property nodes keep the joined string and any marker. The
double-quoted token is gated by `double_quoted_identifiers` on both sides:
with the flag on, `SELECT "x"` is a column and `DATE "x"` rejects; with it off,
`SELECT "x"` is a string and the identifier positions reject. The legacy flag
disables `IDENTIFIER('...')` in the alias, identifier-name, and qualified-name
positions while the expression `IDENTIFIER(...)(args)` form keeps its behavior.
`sqlStandardKeywordBehavior` was removed because the 345-alternative ANSI list
is out of scope and the parser has no keyword table; the default `nonReserved`
behavior is documented. The 76 change initially made relation table,
changelog, and stream names strict and rejected `FROM a.join`; increment 77
corrected that: relation names use the pinned permissive identifier, the
aliases stay strict, and `FROM a.join` parses. The expression `qualifiedName`
was already permissive because Spark's `identifier` admits the
strict-non-reserved words, which preserves `left(...)`, `right(...)`, and pipe
`drop outer.middle.inner`. The flags are public through
`parseSql(..., flags: ...)`, `SqlParserFlags` has value equality, and the
grammar cache is keyed by dialect and flags. The matrix is 183 tested / 2
implemented / 14 partial / 85 missing / 1 out-of-scope; the other row is
175 tested / 2 implemented / 14 partial / 59 missing = 70.80%, and
`backQuotedIdentifier` is credited 1 of 1. The lexer is unchanged at 378
tested / 102 implemented / 2 partial / 0 missing. The gate is 6 FAIL / 29 PASS;
the labelled parity, the statement SHA-256, the corpus, the l0 section, and the
accepted ASTs are unchanged (0 differences, 0 removals, 0 additions over
16,928). The suite has 2325 passing tests and 5 skips.

Increment 77 corrected the relation-name reading. The table, changelog, and
stream multipart names use the pinned permissive `identifier` again, so
`FROM a.join`, `FROM left`, `FROM join`, `FROM a.left`, `FROM a.on`,
`FROM a.using`, `FROM a.inner`, `STREAM a.join`, `STREAM JOIN`, and
`STREAM left` parse; a backticked `join` part and `a.IDENTIFIER('join')` keep
parsing. The alias stays strict: `AS join`, `AS left`, and the implicit
`t join` reject.
The stream/table continuation is resolved by a lookahead, not a second parse:
`FROM stream JOIN t ON true` is the table `stream` joined to `t`, while
`FROM STREAM JOIN` is the stream of `JOIN`; the four STREAM shapes,
`FROM stream AS s`, `FROM stream t`, and the 73/74 cases keep their ASTs. The
DDL, DML, USE, and expression names are unchanged, including the fourteen
`left(...)`/`right(...)`/pipe cases from the 76 probe. The AST probe over the
16,928 accepted statements found 0 differences, 0 removals, and 0 additions;
the reproducers are out of the split, so the l0 section is unchanged. The
labelled parity is 16,530 / 16,271 / 259 / 0 / 0, the statement SHA-256 and the
697/146 corpus are unchanged, and the parser/lexer/gate values are unchanged
(183/2/14/85/1, 378/102/2/0, 6 FAIL / 29 PASS). The suite has 2334 passing
tests and 5 skips.

Increment 78 closed the two stream edges. The FROM-first body heads let the
table alternative run: `FROM stream SELECT 1`, `FROM stream MAP(...)`, and
`FROM stream REDUCE(...)` are the table `stream` with the existing
`fromStatementBody`. The `JOIN t` tie splits on the continuation:
`FROM stream JOIN t ON true` and `USING (a)` are the table `stream` joined to
`t`, while `FROM stream JOIN t`, `FROM STREAM JOIN t` at the end, and
`FROM STREAM JOIN` are the stream of `JOIN` (aliased `t` where written). The
other readings stay: `FROM stream WHERE true` is the stream of `WHERE` aliased
`true`, `FROM stream UNION SELECT 1` is the table union, `FROM stream |> SELECT
*` is the table pipe, and the four STREAM shapes, `FROM stream AS s`,
`FROM stream t`, `FROM stream (t)`, `t JOIN stream (u) ON true`, and the 73/74
cases keep their ASTs. The alias positions stay strict. The lookahead remains a
single pass. The AST probe over the 16,928 accepted statements found 0
differences, 0 removals, and 0 additions; the reproducers are out of the split,
so the l0 section is unchanged. Parity is 16,530 / 16,271 / 259 / 0 / 0, the
statement SHA-256 and the 697/146 corpus are unchanged, and the parser, lexer,
and gate values are unchanged (183/2/14/85/1, 378/102/2/0, 6 FAIL / 29 PASS).
The suite has 2337 passing tests and 5 skips.

Increment 79 credited the seventeen shared six-class rules that are not hints.
The expression core adds the six missing `primaryExpression` alternatives:
`currentLike` (`CURRENT_DATE`, `CURRENT_TIMESTAMP`, `CURRENT_USER`, `USER`,
`SESSION_USER`, `CURRENT_TIME`, `CURRENT_PATH`, still `SqlColumn`),
`timestampadd`/`timestampdiff` (`TIMESTAMPADD`, `DATEADD`, `DATE_ADD`,
`TIMESTAMPDIFF`, `DATEDIFF`, `DATE_DIFF`, `TIMEDIFF` with the eleven
`datetimeUnit` keywords; a string unit stays rejected by the call validation),
and `first`/`any_value`/`last` (the inner `IGNORE NULLS` lowers to the call's
nulls option, and a second argument falls back to the ordinary call, so
`any_value(x, true)` and the `FIRST(x) OVER (...)` window forms keep their
ASTs). The `queryTerm` sixth alternative is the legacy set-operator precedence,
selected by the new `SqlParserFlags.legacySetopsPrecedenceEnabled`; the default
keeps `INTERSECT` binding tighter. The two remaining `operatorPipeRightSide`
alternatives, pipe `PIVOT` and `UNPIVOT`, were already parsed and are credited
with tests. The interval credit covers all twenty `unitInMultiUnits` units, the
six `unitInUnitToUnit` units through the valid ranges, and both error-capturing
rules (`INTERVAL 1 DAY 2 HOURS`, `INTERVAL -'178956970-8' YEAR TO MONTH`); a
numeric range such as `INTERVAL 1 YEAR TO MONTH` stays rejected, matching the
labelled Spark outcome. `withLocalTimeZone` and `withoutTimeZone` cover
`TIMESTAMP WITH LOCAL TIME ZONE`, `TIMESTAMP WITHOUT TIME ZONE`, and
`TIME(p) WITHOUT TIME ZONE`. `functionTableNamedArgumentExpression` and
`functionTableReferenceArgument` add `key => TABLE(...)`: the plain name form
keeps the pre-existing `SqlFunctionCall(TABLE, [name])` AST, while the query,
alias, and partitioning forms lower to `SqlTableArgument`. `collateClause`
takes a multipart name, and `multipartIdentifierList` backs pipe `DROP a.b, c.d`.
`fromClause`, `selectClause`, `relation`, and `tableFunctionCall` leave the
subclause-partial set with tests for the relation list, lateral views, pivot
extensions, the SELECT quantifier and hint-free item list, `LATERAL`, and the
table-argument list. The matrix is 200 tested / 2 implemented / 7 partial / 75
missing / 1 out-of-scope; coverage is select/set 98.63%, with 100.00%, ddl
85.00%, dml 95.12%, describe 98.00%, and other 77.60%, so the gate stays 6 FAIL /
29 PASS until the two hints land. The lexer is 392 tested / 88 implemented / 2
partial / 0 missing. The AST probe over the 16,928 accepted statements found 0
differences, 0 removals, and 0 additions. Parity is 16,530 / 16,271 / 259 / 0 /
0, the statement SHA-256 and the 697/146 corpus are unchanged, and the l0
section is unchanged; only the grammar section of `expected.json` changed. The
suite has 2363 passing tests and 5 skips.

Increment 80 credited the two hint rules and the dml/describe remainder. The
lexer now emits `HENT_START` for `/*+` and `HENT_END` for `*/`; a plain `/*`
stays a block comment, and a nested `/*+` inside a block comment is still one
comment. The `hint` and `hintStatement` rules parse `/*+
hintStatement (COMMA? hintStatement)* */`, and `selectClause` takes the
hints after `SELECT`, so the ordinary SELECT, pipe SELECT, and FROM-statement
SELECT bodies accept them. `SELECT /*+ BROADCAST(t) */ * FROM t`,
`SELECT /*+ COALESCE(1) */ 1`, `SELECT /*+ REPARTITION(1), BROADCAST(t) */ *`,
and the no-comma chain parse and round-trip. `SELECT /*+ */ 1` rejects, and
`invalidHintOffset` still rejects `IDENTIFIER(...)` inside a hint, so
`identifier-clause.sql:230` and `:231` stay labelled rejects. Hints are kept
in the green tree and dropped in lowering; `SELECT /*+ ... */ 1` keeps the
`SELECT 1` AST, and the 16,928-statement probe found 0 differences, 0
removals, and 0 additions.

The DML side adds `WHEN NOT MATCHED BY SOURCE [AND condition] THEN DELETE |
UPDATE SET ...` to `MERGE`, lowered to `SqlMergeDeleteBySource` and
`SqlMergeUpdateSetBySource` so the by-source clause is distinguishable from
the matched delete/update-set actions; the matched and not-matched clauses
keep their order. `insertInto` completes all six alternatives:
`REPLACE WHERE|ON condition` (`SqlInsertReplaceCondition`), `REPLACE USING
(column, ...)` (`SqlInsertReplaceUsing`), and the two `INSERT OVERWRITE
[LOCAL] DIRECTORY` forms (`SqlInsertDirectory`). The table heads also accept
`WITH SCHEMA EVOLUTION`, `WITH (...)` options, a target alias, and `BY NAME`;
the existing `INSERT INTO`/`OVERWRITE`, partition, column-list, `IF NOT
EXISTS`, and `BY NAME` paths keep their ASTs, with the new `SqlInsert` fields
printed only when written. The directory forms reuse `grammar.rowFormat` and
add `SqlCreateFileFormat` (`SqlStoredAsFormat`, `SqlStoredByHandler`),
`SqlFileFormat` (`SqlInputOutputFormat`, `SqlGenericFileFormat`), and
`SqlStorageHandler`. The describe side adds `SHOW
DATABASES|SCHEMAS|NAMESPACES [(FROM|IN) name] [LIKE? '...']` as
`SqlShowKind.databases|schemas|namespaces`, which is the pinned `namespaces`
rule.

The matrix is 209 tested / 2 implemented / 6 partial / 67 missing / 1
out-of-scope. Coverage is select/set/dml/describe 100.00%, with 100.00%, ddl
87.50%, and other 81.20%; the gate is 2 FAIL / 33 PASS. Crediting
`createFileFormat`, `fileFormat`, and `storageHandler`, and the two hint
rules, necessarily raises ddl and other, because those rules are shared with
the dml class; the measured values are recorded here. The lexer is 402 tested
/ 78 implemented / 2 partial / 0 missing. The AST probe over the 16,928
accepted statements found 0 differences, 0 removals, and 0 additions. Parity
is 16,530 / 16,271 / 259 / 0 / 0, the statement SHA-256 and the 697/146 corpus
are unchanged, and the l0 section is unchanged; only the grammar section of
`expected.json` changed. The suite has 2384 passing tests and 5 skips.

Increment 81 completed the DDL constraint, table-element, and
generation/identity/sequence block. `CREATE TABLE` now takes a `tableElementList`
of columns and table constraints. A column accepts `NOT NULL`, `DEFAULT`,
`GENERATED ALWAYS AS (expression)`, `GENERATED (ALWAYS | BY DEFAULT) AS
IDENTITY [(START WITH value | INCREMENT BY value)*]`, `COMMENT`, and column
constraints in any order. A column constraint is `(CONSTRAINT name)?` followed
by `CHECK (expression)`, `UNIQUE`, `PRIMARY KEY`, or `REFERENCES name
[(columns)]`; a table constraint adds `FOREIGN KEY (columns) REFERENCES ...`
and the table-level `UNIQUE`/`PRIMARY KEY (columns)`; `ENFORCED`, `NOT
ENFORCED`, `RELY`, and `NORELY` characteristics parse. The AST adds
`SqlColumnDefinition.generation`/`constraints`, `SqlConstraint`, `SqlGeneration`
(`SqlGeneratedColumn`, `SqlIdentityColumn`), `SqlSequenceOption`, and
`SqlCreateTable.constraints`; existing DDL nodes keep their printed shape when
the new fields are absent. The `CREATE TABLE/TEMPORARY/EXTERNAL` header,
`createTableClauses*` free-order loop (`OPTIONS` with string or expression
values, `PARTITIONED BY`, `SKEWED BY ... ON` with flat or nested constant
lists and `STORED AS DIRECTORIES`, `CLUSTER BY`, `CLUSTERED BY`, `ROW FORMAT`,
`STORED AS|BY`, `LOCATION`, `COMMENT`, `DEFAULT COLLATION`, `TBLPROPERTIES`),
and the trailing `AS query` are implemented, so the reverse clause order now
parses. `CREATE INDEX` uses the pinned `multipartIdentifierPropertyList` with
per-column and trailing `OPTIONS`. The partition transform rule adds
`name(argument, ...)` with `qualifiedName`/constant arguments. `ALTER COLUMN`
adds `(SET|DROP) [NOT] NULL`, `SET DEFAULT expression`, and `DROP DEFAULT`;
`ADD COLUMNS` keeps the `qualifiedColTypeWithPosition` descriptors. `COMMENT
ON ... IS` now takes the pinned `stringLit` (adjacent strings coalesce) or
`NULL`. The `codeLiteral` rule parses `$$...$$` and `$tag$...$tag$` and is
tested through the grammar directly because the metric-view alternative that
uses it is not part of this increment.

The matrix is 247 tested / 2 implemented / 2 partial / 33 missing / 1
out-of-scope. DDL is 200/200 = 100.00%; other is 241/250 = 96.40%, so the gate
is 1 FAIL / 34 PASS. The charter's rough 234/2/2/46/1 undercounted the shared
other-class rules; the tool reports the measured status. The lexer is 414
tested / 66 implemented / 2 partial / 0 missing. The AST probe over the 16,928
accepted statements found 0 differences, 0 removals, and 0 additions. Parity
is 16,530 / 16,271 / 259 / 0 / 0, the statement SHA-256 and the 697/146 corpus
are unchanged, and the l0 section is unchanged; only the grammar section of
`expected.json` changed. The suite has 2401 passing tests and 5 skips.

Increment 82 closed the last gated statement rules and the SET NULL
semantic. `ALTER ... ALTER COLUMN a SET NULL` now lowers to
`SqlAlterNullAction.dropNotNull` (the nullable side), while `SET NOT NULL`
stays `setNotNull` and `DROP NOT NULL` stays `dropNotNull`; `SET DEFAULT` and
`DROP DEFAULT` keep their actions. The extra statement grammar
(`SqlExtraStatement`) adds `SET CATALOG`, `ANALYZE TABLES`, the `ALTER TABLE`
remainder (`REPLACE COLUMNS`, `DROP PARTITION`, `RECOVER PARTITIONS`,
`CLUSTER BY`, `DEFAULT COLLATION`, `ADD`/`DROP CONSTRAINT`), the metric view
over `codeLiteral`, the cursor forms, the `SHOW FUNCTIONS`/`PROCEDURES`/
`CATALOGS`/`COLLATIONS` and `DESCRIBE PROCEDURE` forms, `LOAD DATA`, `ADD`/
`LIST` resources, `DROP INDEX`, `CALL`, the materialized/streaming pipeline
datasets, and `CREATE FLOW ... AS INSERT ...`. The `NAMESPACE` spelling is
accepted for `CREATE`/`ALTER`/`DROP` alongside `SCHEMA` and `DATABASE`. The
quoted configuration forms `SET "key" [= `value`]` and `RESET "key"` use the
pinned `configKey`/`configValue`, and `SET ROLE ...` is the pinned failure
alternative. `unsupportedHiveNativeCommands` has all 44 heads and the
`failNativeCommand` branch rejects them. `SET CATALOG` takes a name rather than
a full expression so the `ErrorParserSuite:67` `SET CATALOG test-test` reject
segment stays rejected.

The matrix is 256 tested / 2 implemented / 0 partial / 26 missing / 1
out-of-scope; every statement class is 250/250 or equivalent, so the gate is
0 FAIL / 35 PASS. The 26 missing are the unclassed compound/scripting rules,
which the pinned `statement` does not include. The lexer is 427 tested / 53
implemented / 2 partial / 0 missing. The AST probe over the 16,928 accepted
statements found 0 differences, 0 removals, and 0 additions. Parity is 16,530 /
16,271 / 259 / 0 / 0, the statement SHA-256 and the 697/146 corpus are
unchanged, and the l0 section is unchanged; only the grammar section of
`expected.json` changed. The suite has 2414 passing tests and 5 skips.

Increment 4 validated the 99 former false accepts. SELECT false accepts fell
from 99 to 0, true rejects rose from 83 to 182, true accepts stayed at 9,598,
and SELECT parity rose from 79.78% to 80.60%. The parser-suite false accepts
fell from 17 to 0. The L0 statement SHA-256 did not change.

