# Spark SQL conformance

This document records the conformance baseline for `rumil_sql` against Apache
Spark 4.2.1. It covers what the parser accepts, what it does not attempt, and
how its acceptance compares with SQLGlot and SQLFluff on the same statements.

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

The defect sites named in the charter were checked against these files before
the parser was changed:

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
2. The split is written to `conformance/statements.jsonl` as
   `{file, index, text}`. The Dart harness and the Python differential read the
   same file.
3. Each statement is classified by its first keyword after leading comments:
   `SELECT`/`WITH` (query), `CREATE`/`ALTER`/`DROP` (DDL),
   `INSERT`/`UPDATE`/`DELETE`/`MERGE` (DML), `SET`, `DESCRIBE`/`SHOW`, and
   other.
4. L0 runs `parseSql` on the query class. A statement is accepted only when the
   result is `Success`; `Partial` and `Failure` count as not accepted.
5. L1 runs the same statements through SQLGlot's `spark` dialect and SQLFluff's
   `sparksql` dialect. A tool accepts a statement when its parse raises no
   exception. L1 measures acceptance agreement, not AST equality.

Outputs are committed: `conformance/statements.jsonl`,
`conformance/l0.json`, and `conformance/differential.json`. The reference
inputs and the Python virtual environment are not committed.

## L0: parse acceptance

The 350 input files produce 18,836 non-empty statements.

| Class | Keywords | Statements | Success | Partial | Failure | Skipped |
|---|---|---:|---:|---:|---:|---:|
| query | `SELECT`, `WITH` | 12,410 | 6,888 | 5,246 | 276 | 0 |
| ddl | `CREATE`, `ALTER`, `DROP` | 2,091 | 0 | 0 | 0 | 2,091 |
| dml | `INSERT`, `UPDATE`, `DELETE`, `MERGE` | 958 | 0 | 0 | 0 | 958 |
| set | `SET` | 624 | 0 | 0 | 0 | 624 |
| describe | `DESCRIBE`, `SHOW` | 173 | 0 | 0 | 0 | 173 |
| other | all other leading keywords | 2,580 | 0 | 0 | 0 | 2,580 |
| total | | 18,836 | 6,888 | 5,246 | 276 | 6,426 |

Query-class acceptance is 6,888 of 12,410 statements (55.5%). 5,246 statements
(42.3%) parse as `Partial`: the green tree round-trips but contains recovery
markers, so the AST is not offered. 276 statements (2.2%) fail to recognize a
statement at all, almost all of them `WITH` queries.

L0 checks, all zero:

| Check | Count |
|---|---:|
| Round-trip failures (`GreenNodeOps.toSource` differs from input) | 0 |
| `Success` without a non-null AST | 0 |
| `Success` with a non-empty error list | 0 |

Every one of the 6,888 `Success` statements round-trips exactly, lowers to a
non-null `SqlSelect`, and has no structural errors. The 6,426 statements in
DDL, DML, `SET`, `DESCRIBE`/`SHOW`, and other classes are counted as skipped,
not as parse failures.

## L1: differential acceptance

Pinned tools:

| Tool | Version | Dialect |
|---|---|---|
| SQLGlot | 30.35.0 | `spark` |
| SQLFluff | 4.5.0 | `sparksql` |
| Python | 3.14.10 | |
| rumil_sql | 0.0.1, `tool/l0.dart` | |

`left_only` means the left tool accepted and the right tool rejected;
`right_only` is the converse. Agreement is
`(both_accept + both_reject) / total`.

All 18,836 statements:

| Pair | Both accept | Both reject | Left only | Right only | Agreement |
|---|---:|---:|---:|---:|---:|
| ours vs SQLGlot | 6,875 | 984 | 13 | 10,964 | 41.7% |
| ours vs SQLFluff | 6,835 | 3,252 | 53 | 8,696 | 53.6% |
| SQLGlot vs SQLFluff | 15,433 | 899 | 2,406 | 98 | 86.7% |

Query class, 12,410 statements:

| Pair | Both accept | Both reject | Left only | Right only | Agreement |
|---|---:|---:|---:|---:|---:|
| ours vs SQLGlot | 6,875 | 163 | 13 | 5,359 | 56.7% |
| ours vs SQLFluff | 6,835 | 819 | 53 | 4,703 | 61.7% |
| SQLGlot vs SQLFluff | 11,466 | 104 | 768 | 72 | 93.2% |

SQLFluff parity on the statement set the parser attempts is 61.7%. On all
18,836 statements it is 53.6%, because the parser does not attempt the 6,426
non-query statements that SQLFluff accepts or rejects on their own terms.

The all-statement figures are dominated by classes the parser does not
attempt. The query-class figures are the useful measure of the SELECT subset.

## Disagreements

Counts below are for the query class unless marked otherwise.

| Category | Count | Meaning |
|---|---:|---|
| Unsupported by us | 5,359 | We reject a query SQLGlot accepts. 10,964 over all classes. |
| Unsupported by the tool | 53 | We accept a query SQLFluff rejects. |
| We reject, both tools accept | 4,641 | Both references accept; the gap is ours. 8,608 over all classes. |
| Genuine difference | 3 | We accept, both tools reject; the parser is more permissive. |
| SQLGlot only | 768 | SQLGlot accepts, SQLFluff rejects. 2,406 over all classes. |
| SQLFluff only | 72 | SQLFluff accepts, SQLGlot rejects. 98 over all classes. |

### Unsupported by us

The 5,359 query-class statements that we reject and SQLGlot accepts, bucketed by
the first missing feature:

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
features counts once, which is why the table sums to 5,359 but does not
partition the gap by every feature it contains. The "other" bucket holds
constructs that no marker above names.

### Unsupported by SQLFluff

We accept 53 query statements that SQLFluff rejects. The sample contains
two kinds:

- Spark forms SQLFluff does not accept, for example `CAST(... AS byte)`,
  `:: byte`, `AS null`, and `GROUP BY` with an alias.
- Statements where our parser is more permissive, listed under Genuine
  differences.

### Genuine differences

A genuine difference is a statement we accept and both references reject, or a
statement where SQLGlot and SQLFluff disagree with each other. Three statements
fall in the first group; the parser is more permissive than both references:

| Statement | Cause |
|---|---|
| `SELECT '2147483648' :: BINT` | The `::` type name accepts any identifier; `BINT` is not a Spark type. |
| `SELECT '2147483648' :: SELECT` | The same permissiveness; a keyword is accepted as a type name. |
| `SELECT * FROM testdata LIMIT key > 3` | Spark parses `LIMIT` as an expression but the analyzer rejects a non-foldable limit. We accept the syntax. |

These are recorded as differences, not fixed in this increment. Type-name
validation and foldability are not part of the four charter fixes. The
tool-to-tool disagreements in the next section are also genuine differences
between the references, not parser defects.

### Tool-to-tool differences

SQLGlot accepts 768 query statements that SQLFluff rejects, and SQLFluff accepts
72 that SQLGlot rejects. Observed SQLGlot-only forms include `CAST(... AS byte)`,
`LEN`, and `GROUP BY` with a select alias. Observed SQLFluff-only forms include
`WINDOW ... AS` and `IDENTIFIER(...)`. Neither tool is treated as the oracle.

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
- `GROUP BY ALL`. Spark 4.2.1 has no `GROUP BY ALL` rule; it is Databricks-only
  syntax. `GROUP BY ALL` still lowers as a column named `ALL`, a known divergence
  that would need a grammar rule to fix.
- Reserved-word enforcement for `AS` aliases. The `AS` branch accepts any
  identifier token, so `AS from` parses; Spark rejects reserved words there.
  This follows the charter's instruction to use `identifierToken` with no stop
  set for the `AS` branch.

Implemented and tested in this increment:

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

# Stage A: fetch and verify the pinned reference.
dart run tool/fetch_reference.dart

# Stage C: split statements and run L0.
dart run tool/l0.dart

# Stage D: L1 differential. The tools are not repo dependencies.
python3 -m venv /tmp/opencode/sql-diff-venv
/tmp/opencode/sql-diff-venv/bin/pip install sqlglot==30.35.0 sqlfluff==4.5.0
/tmp/opencode/sql-diff-venv/bin/python tool/differential.py

# Gates.
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
dart doc
```

`tool/differential.py` takes about two minutes for 18,836 statements on one
core. The script records a 20-second per-statement timeout; no statement hit it
in this run.

## History

This file replaces the master-based coverage figure in `SPIKE.md`. The earlier
figure (689 of 1,014 SELECT statements, 68.0%) came from 18 files fetched from
`apache/spark@master` on 2026-11-29. That is a 7.8% sample of the master input
directory and a different grammar (108,506-byte parser, 325 rules). It is kept
in `SPIKE.md` as a historical measurement only.
