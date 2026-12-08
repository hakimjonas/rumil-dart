# Spike memo: rumil_sql

Scope: prove the architecture for a Spark SQL parser before committing to a
325-rule grammar. This memo records what was built, what the measurements say,
and what Phase 1 should do.

Coverage numbers in this memo that name `apache/spark@master` are historical.
The pinned Spark 4.2.1 baseline is in `CONFORMANCE.md`; that file supersedes
the master-based coverage figure below.

Decisions taken as given: the output is both a green CST and a typed AST, the
parser lives in `rumil_sql`, character-level combinators are the input model,
and the subset is one query with SELECT bodies, set operations, and pipe
operators.

## What was built

Line and declaration counts are at the spike commit (`64f17f4`). The
performance and node-count sections below were measured on this machine on
2026-11-29 with Dart 3.13.1 (JIT), on the 43-query corpus in `test/corpus/`.

| File | Lines | Parser declarations |
|---|---:|---:|
| `lib/src/lexer.dart` | 410 | 34 |
| `lib/src/expression.dart` | 563 | 47 |
| `lib/src/query.dart` | 141 | 12 |
| `lib/src/tokens.dart` | 313 | – |
| `lib/src/ast.dart` | 540 | – |
| `lib/src/lower.dart` | 437 | – |
| `lib/src/parse.dart` | 95 | – |
| `lib/rumil_sql.dart` | 17 | – |
| **total** | **2,515** | **93** |

Tests: 184 cases at the conformance increment, including 43 corpus cases. Gates:
`dart format --output=none --set-exit-if-changed .`, `dart analyze
--fatal-infos` (clean, including `public_member_api_docs` on every public
member), `dart test` (184 passing).

Grammar surface: 12 precedence levels for expressions, 4 predicate forms, 8 atom
forms, 11 statement rules, 34 lexical declarations. Coverage against real Spark
test text, historical master-based measurement: 689 of 1,014 single-SELECT
statements extracted from 18 upstream files parse as `Success` with exact
round-trip and a non-null AST (68.0%). That figure is a 7.8% sample of the
master input directory and is superseded by `CONFORMANCE.md`. The pinned
Spark 4.2.1 baseline parses 6,888 of 12,410 query-class statements (55.5%) as
`Success`, with exact round-trip, a non-null AST, and no errors.

## What worked

**One parse path gives both outputs.** The AST is a walk over the green tree
(`lower.dart`), 437 lines with no grammar of its own. Lowering costs 3.5% of
parse time (77.0 µs against 74.3 µs per query), so the second pass is not a
performance question.

**The lossless invariant held without special cases.** Every corpus query and
every `Partial` test round-trips through `GreenNodeOps.toSource` to the exact
input, including `/**/` before `SELECT`, comments between tokens, a backticked
alias containing `( ,`, and queries split over several lines. The property is
enforced by construction, not by a repair pass: `GreenMissing` is zero-width and
`GreenUnexpected` keeps the skipped text, both from rumil.

**`expectToken` fits missing closers.** Seven call sites: parenthesized
expression, `IN` list, `CAST`, function-call argument list, window
specification, type parameters, and a subquery relation. `SELECT (a`, `SELECT
f(a`, and `SELECT a FROM (SELECT b FROM t` all produce a zero-width placeholder
at the closer's position, a `Partial` at the right offset, and an unchanged
source reconstruction.

**Contextual keywords cost nothing to build.** No keyword enum members, no
keyword table, no reserved-word list in the lexer. A bare word is an identifier
or a keyword according to the grammar position that consumes it, which is what
`nonReserved` in `SqlBaseParser.g4` requires. `SELECT from FROM t`, `SELECT
date FROM t`, and `SELECT value FROM key WHERE year > 1` parse as Spark does.

**Corpus queries written for a different engine parse unchanged.** 43 files
copied from `sql/core/src/test/resources/sql-tests/inputs/` with only an
attribution line added, including
`COUNT(DISTINCT 2,3)`, `count(DISTINCT t.*)`, `HAVING(COUNT(1) > 0)`,
`ORDER BY \`concat_ws( , a, b)\``, and `sum(count(*)) OVER ()`.

## What strained

**`pratt` cannot carry the operator token.** The infix combiners receive only
the two operands: `_compileGetOp` wraps each symbol with
`Mapped(symbol, (_) => PrattOpInfix(...))` in `package:rumil/src/combinators.dart`
(lines 355, 362), discarding the symbol parser's value. In a lossless grammar
the operator's characters must be in the tree, so pratt would either lose them
or need parser-level mutable state to stash them between the symbol parse and
the combiner call. Binary levels therefore use `chainl1`, whose operator parser
can return a closure that captures its own token green:

```dart
symbolToken('+').map((operator) =>
    (left, right) => GreenTree(SqlSyn.binaryExpr, [left, operator, right]))
```

Eight `chainl1` levels replace the single pratt table. The consequence for the
memo: pratt is usable for a typed-only AST and not for a lossless CST without
an API change. A `PrattOperator` variant whose combiner receives the symbol
value would remove the need for the level ladder.

**PEG ordered choice puts longest-match discipline in the grammar.** `<=>` must
be tried before `<=` before `<`, `||` before `|`, `==` before `=`, and `<>`
before `<`. `_symbolOperator` takes symbols in that order and the
comment says why. ANTLR solves this once in the lexer; a character-level PEG
solves it at each call site that competes. The same applies to the
number-versus-identifier rule: `_gluedNumberRun` (forms containing `.` or a
signed exponent) may be followed by a word character, other forms may not, and
`123abc` is a name while `1.5abc` is a number followed by a name.

**Contextual keywords need a stand-in for parse-token prediction.** A bare alias
is ambiguous: in `SELECT a FROM t`, the word after `a` could be an alias or the
`FROM` clause. Spark resolves it by adaptive prediction over the whole
alternative. The spike uses a 45-word stop set (`aliasStopWords`): a bare alias
may be any identifier except a word that introduces a clause or continues an
expression.

The conformance increment fixed the `LIMIT ALL` case this paragraph originally
described: `LIMIT ALL` now lowers to `SqlLimitAll`, and `SELECT ALL` lowers to
`SqlQuantifier.all`. `GROUP BY ALL` is absent from Spark 4.2.1; it is
Databricks-only syntax, so it is not implemented, and lowering `ALL` as a column
is correct for this grammar. The `AS` alias branch now consumes
`identifierToken` with no stop set, so `AS where` parses; bare aliases still use
the stop set. `AS from` also parses, which is valid Spark with the default
`SQL_standard_keyword_behavior=false`: `identifier` admits `strictNonReserved`,
and `FROM` is in `nonReserved`. The parser does not model the `true` mode.
`CONFORMANCE.md` records this dialect limit.

**A dangling operator is not an expression error.** `SELECT a + , b` parses the
item as `a` and leaves `+ , b` for statement-level recovery, because `chainl1`
stops the chain when the right operand fails and un-consumes the operator. The
`Partial` round-trips and reports the region, but the tree does not say "missing
operand". Recovering inside the chain would need a commit point that
`RecoverWith` does not expose.

**Comment openers collide with operators.** The `-` and `/` token parsers must
be guarded against `--` and `/*`, or `a--b` lexes as `a - -b`. These are the
only two comment openers in the subset.

## Trivia pattern

Chosen: **leading trivia, one lexeme wrapper per token.**

```
SqlSyn.token
  GreenToken(ws, " ")
  GreenToken(lineComment, "-- note\n")
  GreenToken(keyword, "SELECT")
```

Every lexeme parser consumes the trivia before it; the last child of the wrapper
is always the significant token. The document ends with an EOF lexeme that holds
whatever trivia precedes end of input. Consequences:

- Every character belongs to exactly one leaf, so the invariant is structural.
- No syntax node carries trivia children, so lowering never filters.
- A lexeme's red node spans its leading trivia plus the token, which is what a
  formatter wants to move.
- A `GreenMissing` placeholder sits immediately after the preceding token and
  before the next token's trivia; for `SELECT (a` it reports at offset 9, right
  after `a`, rather than after the following whitespace.

Alternatives considered and rejected:

| Pattern | Why not |
|---|---|
| Trailing trivia | Needs a synthetic leading-trivia node before the first token, so the first and last positions would use different shapes. |
| Trivia as siblings of syntax children | Requires every lowering path to skip them and makes rust-analyzer-style token queries positional. Cheaper (half the nodes) but the filtering cost moves into every consumer. |
| Trivia in a separate side table | Breaks the "tree is the source of truth" property; the tree would no longer round-trip on its own. |

Cost, measured on a 109-character representative query: 120 green nodes, of
which 34 are lexeme wrappers (28%) and 21 are trivia leaves (17.5%). Over the
corpus the same two categories are 689 wrappers (27.2% of 2,529 nodes) and 449
trivia leaves (17.8%). Removing the wrappers would drop 689 of 2,529 nodes and
keep the same text coverage.

## Contextual keywords

The lexer emits `SqlTok.identifier` for every bare word, including `SELECT`,
`FROM`, and `AND`; `tokenizeSql('select')` returns one identifier. Keyword
classification happens where the grammar asks:

- `keywordToken('from')` matches a word case-insensitively and emits
  `SqlTok.keyword` with the source text preserved.
- `identifierToken()` matches any word, including words that are keywords
  elsewhere, plus backtick-quoted forms.
- Neither parser consults a global list. `nonReserved` in `SqlBaseParser.g4`
  lists 461 words that must all be usable as identifiers, so a parser that
  reserved those words would reject 461 legal names.

Effects measured by the lexer and query tests: all three casings of a keyword
keep their source text; `SELECT selected` is one name; five nonReserved words
used as columns lower correctly; `SELECT from FROM t` succeeds. The cost is the
alias stop set and the quantifier cases described above.

## Green versus AST duplication

The AST is smaller and is not a structural duplicate: 411 AST nodes against
2,529 green nodes over the corpus (16.2%), because the AST drops trivia,
wrappers, punctuation, and parentheses. For the representative query: 120 green
nodes, 15 AST nodes.

The duplication that matters is not size but maintenance: an expression form
appears twice, once as a green node shape in `expression.dart` and once as a
lowering case in `lower.dart`. The two are checked against each other by the AST
tests (12 shape assertions plus the corpus's non-null check), and a mismatch
surfaces as a null or wrong child rather than a silent difference. Measured
cost of lowering: 2.7 µs per query.

## Performance

JIT, after 50 warm-up passes over the corpus, 200 timed passes.

Medians of three runs; the machine is shared, so each figure also has the
observed range.

| Measure | Result |
|---|---|
| Corpus | 43 queries, 5,823 characters, 135.4 characters per query |
| Parse plus lower | 77.0 µs per query (76.5–78.2), 3.3 ms for one corpus pass |
| Green only (no lowering) | 74.3 µs per query (73.2–74.3) |
| Lowering share | 3.5% (3.5–5.0) |
| Lexing only (`tokenizeSql`) | 24.7 µs per query |
| Grammar dispatch share | 68% (77.0 − 24.7 = 52.3 µs) |
| Fastest query | `division.sql`, 23.6 µs (23.2–23.9) |
| Slowest query | `aggregates-multi.sql`, 186.3 µs (185.1–188.6) |
| First parse, cold | 220–400 µs (`aggregates-multi.sql`) |
| Throughput | 1.8 characters per µs (lexing alone: 5.5) |

The stop threshold was one second for the corpus; the measured pass is 3.3 ms,
about 300× under. Lexing is a third of the cost; grammar dispatch (re-trying
token parsers at each position and backtracking) is the rest. A first-character
dispatch on the atom parser, as `tokenizeSql` and the HOCON parser already use,
is the cheapest next experiment; it was not needed to clear the gate and is not
in this increment.

Node counts:

| Tree | Nodes | Detail |
|---|---|---|
| Corpus green | 2,529 | 1,391 trees (689 lexeme wrappers + 702 grammar nodes), 1,138 leaves (689 significant tokens + 449 trivia) |
| Corpus AST | 411 | 9.6 per query |
| Representative green | 120 | for 109 characters |
| Representative AST | 15 | against 31 grammar nodes in the green tree |

## Rules and lines per feature

| Feature | Lines | Declarations |
|---|---:|---:|
| Lexer: trivia, words, strings, numbers, symbols | 410 | 34 |
| Expression: logical layers (`OR`, `AND`, `NOT`) | 15 | 3 |
| Expression: predicates (`IS`, `BETWEEN`, `IN`, `LIKE`) | 99 | 8 |
| Expression: comparison and bitwise levels | 19 | 6 |
| Expression: arithmetic and prefix levels | 21 | 6 |
| Expression: cast postfix, atoms, calls, windows, lists | 195 | 21 |
| Expression: recovery, operators, aliases, helpers | 88 | 3 |
| Statement: document, query, 7 clauses, relations, sort keys | 141 | 12 |
| AST | 540 | 30 types |
| Lowering | 437 | 31 functions |

The grammar files (lexer, expression, query) are 1,114 lines for 93 parser
declarations: 12 lines each including doc comments. The whole package is 2,515
lines for the same 93 declarations, 27 lines each, because each form also needs
an AST class and a lowering case.

## Corpus and exclusions

Corpus: 43 files, one query each, from 16 upstream files; every name is mapped
in `test/corpus/README.md`. Each file starts with a `-- Source:` line, enforced
by `test/corpus_test.dart`.

The triage below is the historical master-based measurement, kept for the
record. The pinned Spark 4.2.1 gap table is in `CONFORMANCE.md`.

Triage of the 18 fetched upstream files (`apache/spark@master`): 1,014
statements matched `^\s*SELECT`, of which 689 parse as `Success`. The 325 that
do not, by the first feature marker that matches:

| Excluded feature | Count |
|---|---:|
| Typed date/time literal or `INTERVAL` | 151 |
| Inline table (`FROM VALUES (...)`) | 62 |
| Subquery in an expression | 32 |
| Shift operators (`<<`, `>>`) | 12 |
| Grouping sets / `CUBE` / `ROLLUP` | 10 |
| `!` as negation, or an empty `IN` list | 8 |
| Hex/binary or adjacent string literals | 7 |
| `DISTRIBUTE BY` / `SORT BY` / `CLUSTER BY` | 7 |
| `LATERAL VIEW` / `PIVOT` / `UNPIVOT` / `TABLESAMPLE` / `QUALIFY` | 5 |
| Table column alias list (`AS t(c1, c2)`) | 5 |
| Join | 4 |
| Numeric type suffix (`1L`, `1.5F`, `1BD`) | 4 |
| Subscript, lambda, or `FILTER (WHERE ...)` | 3 |
| Window frame | 3 |
| Simple `CASE` (operand form) | 2 |
| Hint comment | 2 |
| Set operation | 1 |
| Other | 11 |

The "other" group: qualified star mixed with other arguments, `> >` written as
two tokens, `.e3`, the typed literal `GEO '(10,-6)'`, `::` applied to a
predicate result, and one nested-comment case. The category is assigned by the
first marker that matches, so a statement with several features counts once.

Corpus candidates dropped at the spike commit, and their missing feature:
`SELECT * FROM (SELECT * FROM range(10) LIMIT 5) WHERE id > 3;` (table-valued
function in `FROM`), `SELECT * FROM testdata LIMIT ALL;` (quantifier `ALL`),
`SELECT * FROM testdata LIMIT true;` (non-integer limit is legal in the subset
grammar but semantically rejected by Spark; kept out to avoid implying
otherwise), `select a+20, case b when c then 1 else 0 end from t1;` (simple
`CASE`), `SELECT 127Y, -128Y;` (numeric suffix).

`LIMIT ALL` and the numeric suffixes are now in scope. The conformance harness
covers them in the pinned inputs, and unit tests cover each form. The corpus in
`test/corpus/` was not regenerated in this increment.

## Phase 1–4 projection

Estimates below extrapolate from measured density (27 lines per parser
declaration) and from the historical exclusion table. They are predictions, not
measurements.

**Phase 1: complete the SELECT surface.** Add the 17 named exclusions that
belong to queries: typed date/time literals and `INTERVAL`, inline tables,
subqueries in expressions and `EXISTS`, shift operators, grouping sets, joins
and join criteria, CTEs, `LATERAL VIEW`, `PIVOT`/`UNPIVOT`,
`QUALIFY`, window frames, simple `CASE`, `!` negation, table
column aliases, `DISTRIBUTE BY`/`SORT BY`, higher-order functions and lambdas,
and hint comments as their own node. Roughly 120–150 additional parser
declarations, 3,200–4,100 lines including AST and lowering at the measured 27
lines per declaration and 93 declarations today, against Spark's 325 rules.
Set operations, `COLLATE`, star `EXCEPT`, and pipe operators are implemented
since this memo; the current subset and numbers are in `CONFORMANCE.md`.
Gate: parse-only success over all 207 top-level entries (350 `.sql` files) of
the pinned v4.2.1 inputs, with exact round-trip, and no `Success` whose AST is
wrong for the quantifier cases above.

**Phase 2: DDL and DML.** The statement forms outside `query`: `CREATE`,
`ALTER`, `DROP`, `INSERT`, `UPDATE`, `MERGE`, `DESCRIBE`, `SHOW`, `SET`,
`CACHE`, `EXPLAIN`. These are grammar volume with few precedence questions.
Gate: Spark's `sql-tests/inputs/create-table.sql` family parses.

**Phase 3: dialect divergence and conformance.** `SqlDialect` currently records
a value that no rule reads. Separating `spark`/`spark2`/`databricks` needs the
double-quoted-string versus identifier rule, ANSI mode, and Unity Catalog
statements. Cross-check against SQLGlot's `spark`, `spark2`, `databricks`, and
`hive` dialects and SQLFluff's `sparksql`/`databricks` on shared inputs. Gate:
`CONFORMANCE.md` in the `rumil_parsers` style with a per-dialect table.

**Phase 4: consumers.** A formatter over the green tree, incremental reparse
over `RedTree.findReparseRegion` with `SqlSyn` node kinds as reparsable
boundaries, and serialization. Only after Phase 1, because a formatter fixes the
tree shape.

## Recommendation

Keep character-level parsing for Phase 1.

The evidence: the parse is 77.0 µs per query and 3.3 ms for the corpus, 300×
under the stop threshold; the grammar dispatch a token layer would remove is 68%
of a cost that is already small; and a token layer would not change the green
tree, trivia coverage, recovery, or lowering, because those live above the
input model. Contextual keywords would still be decided at the call site with a
token layer: the layer changes how text is matched, not which words are legal
names. The lexeme wrapper already yields one green per token, so the tree shape
would not change either.

Two conditions would overturn this. First, if Phase 1's wider grammar pushes a
1 KB query past roughly 500 µs, prototype a token layer and compare both paths
on the same corpus; the green and AST tests are the equality oracle. Second, if
pratt's operator-value gap is closed in rumil, revisit the eight-level `chainl1`
ladder and collapse it into one pratt table.

Three follow-ups that are cheaper than a token layer, in order of expected gain: first-character dispatch for the atom parser (attacks the 67% dispatch
share); a pratt variant that passes the operator value to the combiner (removes
the level ladder); and a rule for `GROUP BY ALL` if the Databricks dialect is
added. `LIMIT ALL` and `SELECT ALL` are no longer context ambiguities after the
conformance increment.

## Reproduce

```bash
cd rumil_sql
printf 'dependency_overrides:\n  rumil:\n    path: ../rumil\n' > pubspec_overrides.yaml
dart pub get
dart run tool/measure.dart       # timings and node counts above
dart run tool/fetch_reference.dart
dart run tool/l0.dart
dart test                        # 184 tests, including the corpus
dart analyze --fatal-infos
dart format --output=none --set-exit-if-changed .
```

The performance and node-count measurements above were taken on this machine
on 2026-11-29 with Dart 3.13.1 (JIT) over `test/corpus/`. L1 differential
commands are in `CONFORMANCE.md`.

The historical spike reference was fetched on 2026-11-29 from
`apache/spark@master`: `SqlBaseLexer.g4` (17,727 bytes), `SqlBaseParser.g4`
(108,506 bytes), and `sql/core/src/test/resources/sql-tests/inputs/`. The
current pinned reference is `apache/spark@v4.2.1`, commit
`617618396087429b5627a86ce933bb0f5d6645cb`, with the hashes in
`CONFORMANCE.md`. Neither grammar is vendored.
