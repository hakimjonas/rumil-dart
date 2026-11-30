# Spark SQL conformance

This document records the conformance baseline for `rumil_sql` against Apache
Spark 4.2.1. It covers what the parser accepts, what it does not attempt, how its
acceptance compares with SQLGlot and SQLFluff on the same statements, and the
coverage gate for the SELECT subset.

The parser is SELECT-only. It does not parse DDL, DML, commands, or the query
features listed under [Known gaps](#known-gaps).

## Pinned reference

| Item | Value |
|---|---|
| Repository | `apache/spark` |
| Tag | `v4.2.1` |
| Commit | `617618396087429b5627a86ce933bb0f5d6645cb` |
| Lexer | `SqlBaseLexer.g4`, 15,961 bytes, SHA-256 `08dd0747c33d2ec7d9e070a3e3404ea6e6d11c9160ed3e179df5f7abd9f19842` |
| Parser | `SqlBaseParser.g4`, 79,742 bytes, SHA-256 `22f8da9555b632e8fa7ae8a1fb46f74be20f8e788e78d14d08097235952b06e2` |
| Inputs | `sql/core/src/test/resources/sql-tests/inputs`, 207 top-level entries (197 `.sql` files and 10 directories), 350 `.sql` files recursively, 2,385,621 bytes |
| Inputs tree digest | SHA-256 over the sorted `path<TAB>file-sha256` listing: `ac6e28830d4dea859331ff04df31efbdd31c191c5a633895f5f3ba710d5e6b53` |

`tool/fetch_reference.dart` performs a blobless shallow clone of the tag,
sparse-checks out the two grammar files and the inputs directory, verifies the
commit, and writes the manifest to `.reference/manifest.json`. `.reference/` is
gitignored; the grammar is not vendored.

The defect sites named in the previous hardening charter were checked against
these files before the parser was changed:

| Defect | Pinned location |
|---|---|
| Numeric suffixes | `SqlBaseLexer.g4:609-645` (`BIGINT_LITERAL`, `SMALLINT_LITERAL`, `TINYINT_LITERAL`, `FLOAT_LITERAL`, `DOUBLE_LITERAL`, `BIGDECIMAL_LITERAL`) |
| `setQuantifier` | `SqlBaseParser.g4:1040-1043` (`DISTINCT | ALL`) |
| `LIMIT` | `SqlBaseParser.g4:770` (`LIMIT (ALL | limit=expression)`) |
| Identifier | `SqlBaseParser.g4:37` and `:1729-1732` (`identifier` admits `strictNonReserved` when `SQL_standard_keyword_behavior` is false) |

## Method

1. `tool/l0.dart` walks the pinned inputs in sorted order and splits each file
   into statements with `splitSqlStatements` from `lib/src/split.dart`. The
   splitter tracks single- and double-quoted strings, raw strings, backtick
   identifiers, dollar quoting, line comments, and block comments, so a `;`
   inside any of those contexts does not end a statement.
2. The split is written to `conformance/out/statements.jsonl` as
   `{file, index, text}`. The Dart harness and the Python differential read the
   same file.
3. Each statement is classified by its first keyword after leading comments:
   `SELECT`, `WITH`, `CREATE`/`ALTER`/`DROP` (DDL),
   `INSERT`/`UPDATE`/`DELETE`/`MERGE` (DML), `SET`, `DESCRIBE`/`SHOW`, and
   other. `SELECT` and `WITH` form the query class; they are reported separately
   and together.
4. L0 runs `parseSql` on the query class. A statement is accepted only when the
   result is `Success`; `Partial` and `Failure` count as not accepted. Every
   `Partial` gets a three-part reason: nearest construct, expected token, and
   cause. The cause is classified from a 40-character backward window and a
   24-character forward window around the first error, with syntax markers
   before function names. Every `Failure` gets a `failureReason` with the
   statement keyword (`WITH` becomes `CTE`) and the first error text.
5. L1 runs the same statements through SQLGlot's `spark` dialect and SQLFluff's
   `sparksql` dialect. A tool accepts a statement when its parse raises no
   exception. L1 measures acceptance agreement, not AST equality.

Generated outputs go to `conformance/out/`, which is gitignored. Only the
summary in `conformance/expected.json` is committed. It records the by-class
counts, the three L0 checks, the inputs tree digest, the statement count, the
SHA-256 of `statements.jsonl`, `partialCauses`, `endOfInputByCause`,
`failureCauses`, and the secondary partial fields. The CI `conformance` job
fetches the pinned tag and runs `tool/l0.dart --check`, which fails when the
current summary differs from `expected.json`. L1 is run manually.

## L0: parse acceptance

The 350 input files produce 18,836 non-empty statements.

| Class | Statements | Success | Partial | Failure | Skipped | Acceptance |
|---|---:|---:|---:|---:|---:|---:|
| select | 12,134 | 6,888 | 5,246 | 0 | 0 | 56.8% |
| with | 276 | 0 | 0 | 276 | 0 | 0.0% |
| query | 12,410 | 6,888 | 5,246 | 276 | 0 | 55.5% |
| ddl | 2,091 | 0 | 0 | 0 | 2,091 | out of scope |
| dml | 958 | 0 | 0 | 0 | 958 | out of scope |
| set | 624 | 0 | 0 | 0 | 624 | out of scope |
| describe | 173 | 0 | 0 | 0 | 173 | out of scope |
| other | 2,580 | 0 | 0 | 0 | 2,580 | out of scope |
| total | 18,836 | 6,888 | 5,246 | 276 | 6,426 | |

SELECT acceptance is 6,888 of 12,134 (56.8%). WITH/CTE acceptance is 0 of 276.
The combined query class is 6,888 of 12,410 (55.5%). The 276 WITH statements all
fail at the statement root: the parser has no CTE rule. The 6,426 non-query
statements are skipped, not failed.

L0 checks, all zero:

| Check | Count |
|---|---:|
| Round-trip failures (`GreenNodeOps.toSource` differs from input) | 0 |
| `Success` without a non-null AST | 0 |
| `Success` with a non-empty error list | 0 |

Every one of the 6,888 `Success` statements round-trips exactly, lowers to a
non-null `SqlSelect`, and has no structural errors.

### Partial causes

Each `Partial` carries a three-part label from `tool/partial_reason.dart`:
the nearest enclosing construct in the green tree (`nodeAt(errorOffset)` plus
ancestors over the clause and expression kinds), the expected token or a
construct-specific fallback, and a cause classified from a 40-character backward
window plus a 24-character forward window around the first error. The cause is
the primary view; construct and expected remain in the per-statement `reason`
object and in the secondary `partialReasons` summary.

The 5,246 `Partial` statements, top 15 causes plus the remainder:

| Cause | Statements |
|---|---:|
| `subquery` | 840 |
| `join` | 640 |
| `inline table` | 555 |
| `typed literal` | 487 |
| `interval` | 479 |
| `set operation` | 346 |
| `COLLATE` | 194 |
| `hex/binary` | 125 |
| `lambda` | 103 |
| `groupByClause` | 95 |
| `FILTER` | 87 |
| `grouping sets` | 84 |
| `predicate` | 81 |
| `window frame` | 78 |
| `fromClause` | 70 |
| Other | 982 |
| total | 5,246 |

The cause classifier checks syntax markers before function names, so
`to_csv(named_struct('n', 1, X'00'))` is `hex/binary`, not `named_struct`.
`EXISTS` and `(SELECT`/`(WITH` are checked before `VALUES(`, so a `FROM VALUES`
statement with `EXISTS` is `subquery`, not `inline table`. Both precedences are
covered by tests.

The former 1,904 "end of input" cases, top 15 causes plus the remainder:

| Cause | Statements |
|---|---:|
| `subquery` | 553 |
| `typed literal` | 340 |
| `interval` | 211 |
| `COLLATE` | 171 |
| `lambda` | 84 |
| `hex/binary` | 83 |
| `window frame` | 78 |
| `fromClause` | 64 |
| `join` | 47 |
| `set operation` | 47 |
| `try_cast` | 27 |
| `identifier range` | 22 |
| `udf` | 20 |
| `function range` | 13 |
| `symbol <` | 12 |
| Other | 132 |
| total | 1,904 |

The largest end-of-input cause is a subquery, followed by typed literals and
intervals. These are the first three backlog items after the cause pass.

The old construct-and-expected labels remain in `partialReasons` for continuity.
The first recovery boundary remains a secondary field:

| First recovery boundary | Statements |
|---|---:|
| End of input | 1,904 |
| `,` | 797 |
| `join` | 700 |
| `)` | 533 |
| Skipped region (no clause boundary) | 521 |
| `from` | 246 |
| `union` | 186 |
| `group` | 102 |
| `where` | 92 |
| `except` | 79 |
| Other | 86 |
| total | 5,246 |

### Failure causes

Every `Failure` carries a `failureReason` with the statement keyword and the
first error text. The aggregate:

| Cause | Statements |
|---|---:|
| CTE (`WITH` at the statement root) | 276 |
| other | 0 |
| total | 276 |

All 276 failures start with `WITH` and fail at the statement root; the parser
has no CTE rule, and every failure reports the same first error text
(`keyword "select" at 1:1`). The charter expected a 244 CTE + 32 other split.
That split is not reproducible on the pinned corpus with the available reason
data: there is no statement-class or first-error distinction between the 276.
The measured split is recorded here. A different definition of "other" would
need a named signal; none is present.


## L1: differential acceptance

Pinned tools:

| Tool | Version | Dialect |
|---|---|---|
| SQLGlot | 30.35.0 | `spark` |
| SQLFluff | 4.5.0 | `sparksql` |
| Python | 3.14.10 | |
| rumil_sql | 0.0.1, `tool/l0.dart` | |

Query class, 12,410 statements:

| Pair | Both accept | Both reject | Left only | Right only | Agreement |
|---|---:|---:|---:|---:|---:|
| ours vs SQLGlot | 6,875 | 163 | 13 | 5,359 | 56.7% |
| ours vs SQLFluff | 6,835 | 819 | 53 | 4,703 | 61.7% |
| SQLGlot vs SQLFluff | 11,466 | 104 | 768 | 72 | 93.2% |

All-statement agreement is not used as a headline. 6,426 of the 18,836
statements are non-query classes that the parser does not attempt; including
them measures the skipped classes, not the SELECT subset.

### Three-way acceptance

The pairwise tables overlap. The three-way table separates the 5,359
SQLGlot-accepted gaps from the 4,641 that both tools accept:

| Ours | SQLGlot | SQLFluff | Statements |
|---:|---:|---:|---:|
| accept | accept | accept | 6,825 |
| accept | accept | reject | 50 |
| accept | reject | accept | 10 |
| accept | reject | reject | 3 |
| reject | accept | accept | 4,641 |
| reject | accept | reject | 718 |
| reject | reject | accept | 62 |
| reject | reject | reject | 101 |
| | | total | 12,410 |

The 5,359 gap (we reject, SQLGlot accepts) is 4,641 both-tools-accept plus 718
SQLGlot-only. The 768 SQLGlot-only pairwise count includes 50 statements that we
accept and SQLFluff rejects. The 4,641 figure is a subset of the 5,359, not a
separate gap.

## Disagreements

Counts are for the query class.

| Category | Count | Meaning |
|---|---:|---|
| Unsupported by us | 5,359 | We reject, SQLGlot accepts. 4,641 are accepted by both tools. |
| Unsupported by the tool | 53 | We accept, SQLFluff rejects. |
| Tool strictness | 3 | We accept, both tools reject; the Spark grammar accepts them. |
| SQLGlot only, we reject | 718 | SQLGlot accepts, SQLFluff and we reject. |
| SQLFluff only, we reject | 62 | SQLFluff accepts, SQLGlot and we reject. |

The three-way table is the disjoint partition. The category rows overlap: the
three tool-strictness statements are part of the 53 that we accept and SQLFluff
rejects, and the 4,641 both-tools-accept statements are part of the 5,359
SQLGlot-accepted gap.

### Unsupported by us

The 5,359 query-class statements that we reject and SQLGlot accepts, grouped by
the per-statement cause:

| Cause | Statements |
|---|---:|
| `subquery` | 837 |
| `join` | 623 |
| `inline table` | 544 |
| `typed literal` | 487 |
| `interval` | 474 |
| `set operation` | 346 |
| `CTE` | 274 |
| `COLLATE` | 194 |
| `hex/binary` | 119 |
| `lambda` | 103 |
| `groupByClause` | 93 |
| `FILTER` | 87 |
| `grouping sets` | 84 |
| `predicate` | 81 |
| `window frame` | 78 |
| Other | 935 |
| total | 5,359 |

Of the 935 "other", 269 use a fallback cause (`identifier ...`, `symbol ...`,
`literal`, `number`, or `unclosed ...`); the rest are function names and
lower-frequency constructs. The cause table is the primary gap view.

The first-feature markers remain as a secondary cross-check:

| First missing feature | Statements |
|---|---:|
| Typed date/time or `INTERVAL` literal | 1,011 |
| Other | 713 |
| Join | 575 |
| Inline table (`FROM VALUES`) | 555 |
| Subquery in expression | 536 |
| Set operation | 410 |
| CTE (`WITH`) | 244 |
| Hex/binary or adjacent string literals | 222 |
| `COLLATE` expression | 180 |
| Multiple `FROM` relations | 172 |
| Table column alias list | 129 |
| Grouping sets, `CUBE`, or `ROLLUP` | 98 |
| Lambda or named argument | 94 |
| Window frame | 86 |
| `FILTER (WHERE ...)` | 72 |
| `LATERAL VIEW`, `PIVOT`, `UNPIVOT`, `TABLESAMPLE`, or `QUALIFY` | 69 |
| CTE in a subquery | 52 |
| `EXTRACT(field FROM ...)` | 52 |
| Subscript | 24 |
| Complex type (`ARRAY<...>`, `MAP<...>`, `STRUCT<...>`) | 22 |
| Shift operators | 16 |
| Simple `CASE` | 10 |
| `!` negation or empty `IN` list | 8 |
| Double-quoted identifier | 7 |
| `DISTRIBUTE BY`, `SORT BY`, or `CLUSTER BY` | 2 |

The category is the first marker that matches. A statement with several missing
features counts once. The CTE count differs between the two views (244 vs 274)
because the cause pass also labels CTE-shaped partials, while the feature marker
counts only the first matching unsupported feature.

The 713 first-feature "other" statements, by cause:

| Cause | Statements |
|---|---:|
| `subquery` | 95 |
| `predicate` | 64 |
| `groupByClause` | 53 |
| `literal` | 49 |
| `function range` | 43 |
| `udf` | 34 |
| `array` | 32 |
| `window` | 30 |
| `try_cast` | 25 |
| `nulls ordering` | 24 |
| `symbol \|` | 22 |
| `transform` | 21 |
| `inline table` | 18 |
| `CTE` | 13 |
| `fromClause` | 13 |
| Other | 177 |
| total | 713 |

Of the 177 "other", 118 use a fallback cause. The cause pass lowers the
unclassified remainder from the marker pass's 560 to 118.

Tertiary diagnostics over the same 713 statements, by first token after
`SELECT` or `WITH`:

| First token | Statements |
|---|---:|
| `*` | 188 |
| `company` | 48 |
| `'` | 45 |
| `(` | 33 |
| `a` | 28 |
| `transform` | 26 |
| `udf` | 26 |
| `employee_name` | 25 |
| `try_cast` | 25 |
| `1` | 22 |
| Other | 247 |
| total | 713 |

A marker-family pass:

| Marker | Statements |
|---|---:|
| function `udf` | 47 |
| function `array` | 32 |
| function `transform` | 31 |
| function `try_cast` | 25 |
| function `struct` | 10 |
| function `map` | 5 |
| `FILTER` | 2 |
| function `named_struct` | 1 |
| unknown | 560 |
| total | 713 |

The marker families also include `from_json`, `to_json`, `date_add`,
`date_sub`, `regexp_*`, `=>`/`->`, subscript, `COLLATE`, `EXCEPT`, `REPLACE`,
window frames, `X'`/`B'`, and adjacent string literals; none matched in this
remainder. The marker pass is diagnostic; the cause table above is the primary
view.

### Tool strictness

Three statements are accepted by `rumil_sql` and rejected by both references.
They are not parser defects:

| Statement | Why the grammar accepts it |
|---|---|
| `SELECT '2147483648' :: BINT` | `primitiveType` includes `unsupportedType=identifier` (`SqlBaseParser.g4:1515-1519`), so any identifier is a syntactically valid type name. Spark analysis rejects the unknown type. |
| `SELECT '2147483648' :: SELECT` | The same rule: a keyword is an identifier for `primitiveType`. Analysis rejects it. |
| `SELECT * FROM testdata LIMIT key > 3` | `LIMIT` takes an expression in `SqlBaseParser.g4:770`; the expression is not foldable, and Spark analysis rejects it. |

SQLGlot and SQLFluff reject these at parse time. The difference is tool
strictness or parse-versus-analysis, not a grammar difference. No new
"we accept, Spark grammar rejects" case is known.

### Unsupported by the tool

We accept 53 query statements that SQLFluff rejects. They are Spark forms
SQLFluff does not cover, for example `CAST(... AS byte)`, `:: byte`, `AS null`,
and `GROUP BY` with an alias. The three parser-accepted statements above are also
in this set.

### Tool-to-tool differences

The three-way table gives the counts. SQLGlot accepts 718 query statements that
both we and SQLFluff reject; SQLFluff accepts 62 that both we and SQLGlot reject.
Observed SQLGlot-only forms include `CAST(... AS byte)`, `LEN`, and `GROUP BY`
with a select alias. Observed SQLFluff-only forms include `WINDOW ... AS` and
`IDENTIFIER(...)`. Neither tool is treated as the oracle.

## Coverage gate

`tool/gate.dart` asserts the merge gate. It reads
`conformance/out/l0.json`, `conformance/out/differential.json`, and the committed
`conformance/expected.json`; it fails closed if the outputs were produced from a
different pin (commit, inputs tree digest, statement count, or statement
SHA-256), then prints the five gated checks. `--json` writes machine output. It
exits 0 only when every gate passes.

| Gate | Threshold | Current | Result |
|---|---|---:|---|
| Query-class acceptance | at least 80.0% (9,928 of 12,410), `Success` only | 6,888 (55.5%) | FAIL |
| SQLFluff agreement, query class | at least 80.0% | 61.7% | FAIL |
| Round-trip failures | 0 | 0 | PASS |
| `Success` without AST | 0 | 0 | PASS |
| `Success` with errors | 0 | 0 | PASS |

The command exits 1 today. Ungated: SQLGlot agreement is 56.7%, and SELECT-only
acceptance is 56.8%. The distance to the L0 gate is 3,040 additional `Success`
statements.

Two further merge conditions are checked by the test suite and the differential
review, not by `tool/gate.dart`:

- The curated AST suite passes, with no new wrong-AST `Success`.
- There are no new "we accept, Spark grammar rejects" cases beyond the
  documented parse-versus-analysis set.

The CI `conformance` job runs `tool/l0.dart --check`, the drift check against
`expected.json`. It does not run the 80% gate. The merge decision runs
`tool/gate.dart` after a manual differential run.

```bash
dart run tool/gate.dart
dart run tool/gate.dart --json
```

## Known gaps

The parser implements one SELECT statement with these clauses: `SELECT [ALL |
DISTINCT]`, `FROM` with one relation, `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY`,
and `LIMIT ALL | expression`.

Not implemented in this increment:

- DDL, DML, `SET`, `DESCRIBE`/`SHOW`, and all other commands.
- Joins, multiple `FROM` relations, CTEs, set operations, and subqueries in
  expressions.
- Inline tables (`FROM VALUES`), table-valued functions, `LATERAL VIEW`,
  `PIVOT`, `UNPIVOT`, `TABLESAMPLE`, and `QUALIFY`.
- Typed date/time literals and `INTERVAL`, hex/binary literals, adjacent string
  literals, complex type constructors, subscripts, `COLLATE`, `EXTRACT`, window
  frames, `FILTER (WHERE ...)`, lambdas, and table column alias lists.
- `GROUP BY ALL`. Spark 4.2.1 has no `GROUP BY ALL` rule, so lowering `ALL` as a
  column is correct for this grammar. It is a Databricks dialect gap, not a
  Spark divergence.
- `SQL_standard_keyword_behavior=true`. The parser models Spark's default
  `false`: `identifier` admits `strictNonReserved` (`SqlBaseParser.g4:37`,
  `:1729-1732`), and `FROM` is in `nonReserved`, so `AS from` is valid Spark
  syntax. The ANSI keyword mode is not modelled.

Implemented and tested in the previous increment:

- Numeric suffixes `L`, `S`, `Y`, `F`, `D`, and `BD` are part of the number
  token; `SqlNumber.raw` keeps the source text. Lowercase forms such as `1l`
  remain identifiers.
- `SELECT ALL` and `SELECT DISTINCT` lower to `SqlQuantifier.all` and
  `SqlQuantifier.distinct`.
- `LIMIT ALL` lowers to `SqlLimitAll`; `LIMIT expression` lowers to
  `SqlLimitExpression`.
- `AS` aliases accept any identifier; bare aliases keep the clause stop set.

## Reproduce

```bash
cd rumil_sql
printf 'dependency_overrides:\n  rumil:\n    path: ../rumil\n' > pubspec_overrides.yaml
dart pub get

# Fetch and verify the pinned reference.
dart run tool/fetch_reference.dart

# Split statements and run L0. Outputs go to conformance/out/.
dart run tool/l0.dart
dart run tool/l0.dart --check          # compare with conformance/expected.json
dart run tool/l0.dart --write-expected # update expected.json deliberately

# L1 differential. The tools are not repo dependencies.
python3 -m venv /tmp/opencode/sql-diff-venv
/tmp/opencode/sql-diff-venv/bin/pip install sqlglot==30.35.0 sqlfluff==4.5.0
/tmp/opencode/sql-diff-venv/bin/python tool/differential.py

# Merge gate. Expected exit 1 until the coverage gate passes.
dart run tool/gate.dart
dart run tool/gate.dart --json

# Package gates.
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
dart doc
```

`tool/differential.py` takes about two minutes for 18,836 statements on one
core. The script records a 20-second per-statement timeout; no statement hit it
in this run. It writes the statement SHA-256 and the reference alongside the
per-statement outcomes so `tool/gate.dart` can reject mismatched outputs.

The CI `conformance` job fetches the pinned tag with `tool/fetch_reference.dart`
and runs `tool/l0.dart --check`. A mismatch with `conformance/expected.json`
fails the job. The 80% gate is not a CI job until it passes; the merge decision
runs `tool/gate.dart` after the manual differential.

## History

This file replaced the master-based coverage figure in `SPIKE.md`. The earlier
figure (689 of 1,014 SELECT statements, 68.0%) came from 18 files fetched from
`apache/spark@master` on 2026-11-29. That is a 7.8% sample of the master input
directory and a different grammar (108,506-byte parser, 325 rules). It is kept
in `SPIKE.md` as a historical measurement only.
