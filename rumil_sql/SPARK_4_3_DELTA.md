# Spark 4.3.0 delta

Measured from `1e2fd8b` against the pinned Spark 4.2.1 and 4.3.0 artifacts.
No parser behavior changed; the only code change is reference/output
parameterization in `tool/`.

## A. Pins

| | 4.2.1 | 4.3.0 |
|---|---|---|
| Tag | `v4.2.1` | `v4.3.0` |
| Commit | `617618396087429b5627a86ce933bb0f5d6645cb` | `98bc0212c94705434471627068f41e374ccab143` |
| `SqlBaseParser.g4` | 79,742 B, `22f8da95…952b06e2` | 84,871 B, `e1af253a…4819e5485d` |
| `SqlBaseLexer.g4` | 15,961 B, `08dd0747…df5f7abd9f19842` | 16,419 B, `956e2562…b8c5fdfa0c` |
| Inputs | 350 files / 2,385,621 B, tree `ac6e2883…5e6b53` | 368 files / 2,605,268 B, tree `17d72497…ca0231` |
| Top-level input entries | 207 (197 top-level `.sql`) | 225 (215 top-level `.sql`) |
| Results | 349 files / 5,704,195 B, tree `78a3d9d0…7250ba` | 367 files / 6,127,434 B, tree `ed94105b…8098824` |
| Analyzer results | 344 files / 9,421,743 B, tree `37ff22b6…d7bd88fd` | 362 files / 10,090,208 B, tree `95a81774…284bb543` |
| Parser suites | 15 files / 523,649 B, tree `c0add074…7c25c2` | 16 files / 630,349 B, tree `e8500603…8d4d2976` |

The sparse-checkout paths are unchanged. The manifest records the full
per-file byte counts and SHA-256 values under each reference directory.

## B. Grammar delta

| Count | 4.2.1 | 4.3.0 | Delta |
|---|---:|---:|---:|
| Parser rules | 285 | 306 | +21 |
| Parser alternatives | 1,552 | 1,630 | +78 |
| Lexer rules (non-fragment) | 482 | 505 | +23 |
| Lexer fragments | 6 | 6 | 0 |

### Added parser rules (21)

`asofJoinCriteria`, `asofJoinType`, `autoCdcBody`, `autoCdcColumnsClause`,
`autoCdcCommand`, `autoCdcDeleteClause`, `autoCdcParameters`,
`autoCdcSequenceByClause`, `autoCdcStoredAsClause`,
`autoCdcTrackHistoryClause`, `binByClause`, `columnComment`,
`columnCommentList`, `joinPostfix`, `jsonTable`, `jsonTableColumn`,
`jsonTableOnErrorClause`, `singleTemporalTableIdentifier`,
`temporalTableIdentifier`, `temporalTableIdentifierReference`, `unnest`.

### Changed parser rules (9)

| Rule | 4.2 → 4.3 alternatives | Change |
|---|---:|---|
| `statement` | 92 → 95 | `SHOW TABLES`/`TABLE EXTENDED`/`PARTITIONS` gain `(AS JSON)?`; `COMMENT ON TABLE ... COLUMN (...)` and `COMMENT ON COLUMN`; pipeline `AS query \| FLOW autoCdcBody`; `createFlowAutoCdc` |
| `joinRelation` | 2 → 3 | adds `asofJoinType ASOF JOIN ... asofJoinCriteria`; the ordinary join uses `joinPostfix?` |
| `relationExtension` | 3 → 4 | adds `binByClause` |
| `relationPrimary` | 7 → 9 | adds `unnest` and `jsonTable`; temporal identifier reference |
| `operatorPipeRightSide` | 13 → 14 | adds `binByClause` |
| `nonTrivialPrimitiveType` | 9 → 11 | `TIMESTAMP(p)` precision; `TIMESTAMP_LTZ(p)` and `TIMESTAMP_NTZ(p)` |
| `trivialPrimitiveType` | 18 → 16 | `TIMESTAMP_LTZ`/`TIMESTAMP_NTZ` move to the non-trivial rule |
| `nonReserved` | 410 → 431 | 21 new non-reserved keywords |
| `ansiNonReserved` | 345 → 365 | 20 new ANSI non-reserved keywords |

No parser rule was removed.

### Added lexer tokens (23)

`ALIGN`, `APPLY`, `ASOF`, `AT_SIGN`, `AT_VERSION`, `AUTO`, `BIN`,
`BIN_DISTRIBUTE_RATIO`, `BIN_END`, `BIN_START`, `CDC`, `ERROR`, `HISTORY`,
`JSON_TABLE`, `LOCALTIME`, `MATCH_CONDITION`, `ORDINALITY`, `SCD`, `SEQUENCE`,
`TRACK`, `UNIFORM`, `UNNEST`, `WIDTH`.

No existing token rule changed. `AT_SIGN` (`@`) and `AT_VERSION` (`@V`) are
new literals not yet in the lexer's symbol table; the 4.3 matrix reports them
missing.

### Classification

- **Additive:** 21 parser rules, 23 lexer tokens, and the keyword-list growth.
- **Modifying:** 9 parser rules (net +8 syntax alternatives, plus the
  `nonReserved`/`ansiNonReserved` keyword-list growth). No lexer rule changed.
- **Removing:** none. The `trivialPrimitiveType` change moves two type names
  into `nonTrivialPrimitiveType`; the accepted type syntax is not removed.

## C. Corpus delta

| Count | 4.2.1 | 4.3.0 | Delta |
|---|---:|---:|---:|
| Split statements | 18,836 | 20,152 | +1,316 |
| Statement SHA-256 | `3189abfd…f4e61848d2` | `4751a925…2128edaf2` | changed |
| Input files with statements | 309 | 327 | +18 |
| Results files | 349 | 367 | +18 |
| Analyzer files | 344 | 362 | +18 |
| Parser suites | 15 | 16 | +1 |

Added input files (18): `bin-by.sql`, `counter-diff.sql`,
`distinct-map-aggregates.sql`, the ten `join-asof-*.sql` files,
`set-operations-unsupported-types.sql`, `time-window.sql`,
`timestamp-ltz-nanos.sql`, `timestamp-ntz-nanos.sql`, `unnest.sql`.
No input file was removed.

Added statement texts: 1,352. Removed statement texts: 56.
Label flips for identical statement text: **0** (no 4.2 accept became a 4.3
reject, or the reverse). The 4.3 corpus instead adds new files and statements.

Exclusion counts under both pins:

| Category | 4.2.1 | 4.3.0 |
|---|---:|---:|
| `singleCharacterPipeOperator.enabled=false` | 2 | 2 |
| `bangEqualsNot=true` | 5 | 5 |
| `viewSchemaBindingMode=false` | 4 | 4 |
| Inner-execution `EXECUTE IMMEDIATE` | 9 | 9 |
| Pre-substitution Hive template | 1 | 1 |

The 4.3 oracle prints these counts and requires them to match the previous
4.3 run; the second run matched.

Alignment under 4.3: `unmatchedBlocks` 2,932 (config-variant 2,804,
scripting-harness 125, text-mismatch 3); `unmatchedStatements` 2,293
(scripting-harness 2,280, text-mismatch 12, ignored-input 1). The scripting
harness statements are outside the labelled comparison, so the labelled total
is 17,838 rather than 20,152.

## D. Current parser against 4.3

| | Value |
|---|---:|
| Labelled statements | 17,838 |
| Spark accepted / rejected | 17,565 / 273 |
| Parser accepted / rejected | 17,177 / 273 |
| True accepts / true rejects | 17,177 / 273 |
| False accepts / false rejects | 0 / 388 |
| Parity | 97.82% |

| Class | Labelled | Spark acc/rej | True acc/rej | FA | FR | Parity |
|---|---:|---:|---:|---:|---:|---:|
| select | 13,537 | 13,311 / 226 | 12,933 / 226 | 0 | 378 | 97.21% |
| with | 278 | 274 / 4 | 271 / 4 | 0 | 3 | 98.92% |
| ddl | 2,180 | 2,160 / 20 | 2,155 / 20 | 0 | 5 | 99.77% |
| dml | 873 | 873 / 0 | 872 / 0 | 0 | 1 | 99.89% |
| set | 301 | 293 / 8 | 293 / 8 | 0 | 0 | 100.00% |
| describe | 173 | 166 / 7 | 166 / 7 | 0 | 0 | 100.00% |
| other | 496 | 488 / 8 | 487 / 8 | 0 | 1 | 99.80% |
| overall | 17,838 | 17,565 / 273 | 17,177 / 273 | 0 | 388 | 97.82% |

False-reject samples: `BIN BY` (`bin-by.sql:3–7`), nanosecond
`TIMESTAMP_LTZ(p)`/`TIMESTAMP_NTZ(p)` casts (`cast.sql:70–72`),
`COMMENT ON TABLE ... COLUMN (...)` (`identifier-clause.sql:168`), and the ASOF
join containers/cross-feature statements (`join-asof-containers.sql`,
`join-asof-crossfeature.sql`). There are no false accepts.

L0 structural checks on the 4.3 split: round-trip failures 0, successes without
AST 0, successes with errors 0. Query class: 13,824 statements, 13,207
successes, 606 partials, 11 failures.

Grammar matrix against the 4.3 grammar (implementation credits unchanged from
the 4.2 audit): 306 parser rules / 1,630 alternatives; 250 tested,
2 implemented, 6 partial, 47 missing, 1 out-of-scope. Lexer: 511 rules
(505 non-fragment), 433 tested, 68 implemented, 2 partial, 2 missing.

| Class | Rules | Covered | Coverage |
|---|---:|---:|---:|
| select | 155 | 141 | 90.97% |
| with | 20 | 20 | 100.00% |
| ddl | 209 | 195 | 93.30% |
| dml | 173 | 159 | 91.91% |
| set | 155 | 141 | 90.97% |
| describe | 159 | 145 | 91.19% |
| other | 269 | 244 | 90.71% |

The 4.3 grammar adds 21 rules: 19 are classed (ASOF join, JSON table, UNNEST,
BIN BY, auto CDC, column comments) and 2 are outside the seven classes
(`singleTemporalTableIdentifier`, `temporalTableIdentifier`). The modified
rules that are now partial or missing are the expected gaps: `statement`
(95/92), `relationExtension` (4/3), `joinRelation` (3/2), `relationPrimary`
(9/7), `nonTrivialPrimitiveType` (11/9), `operatorPipeRightSide` (14/13), and
the 19 new classed rules.

## E. Decision inputs and recommendation

| Input | Measured value | Implication |
|---|---|---|
| Additive / modifying / removing | 21 rules + 23 tokens added; 9 rules modified; 0 removed | A single version flag can gate the additions; no removal switch is needed |
| Flag surface | 21 new rules, 29 new-rule alternatives, net +8 syntax alternatives, 23 tokens | One `spark_version` flag on the grammar entry points is tractable; a flag per rule is not |
| Changed rules with existing AST/lowering | `joinRelation`, `relationExtension`, `relationPrimary`, `nonTrivialPrimitiveType`, `operatorPipeRightSide`, `statement` | ASOF, BIN BY, UNNEST, JSON_TABLE, temporal identifiers, COMMENT ON COLUMN and auto CDC need new AST nodes; 4.2 nodes are unchanged |
| 4.3 false rejects by class | 388 total: select 378, with 3, ddl 5, dml 1, other 1 | The 4.3 target is mostly select work: ASOF, BIN BY, JSON_TABLE, UNNEST, nanos |
| 4.3 false accepts from removals | 0 | Removals do not force a flag; the only type move is syntax-preserving |
| Corpus growth | +1,316 statements, +18 files; 1,352 added texts, 56 removed; 0 label flips on shared text | The 4.3 corpus cannot be compared under the 4.2 labels; a per-version expected artifact is needed |
| Suite delta | 15 → 16 files; adds `SqlStatementSplitterSuite.scala` (42,401 B) | Splitter work, not parser work; do not transcribe it this increment |

**Recommendation: hybrid.** Use one runtime `spark_version` flag to gate the 21
added rules, the net +8 syntax alternatives, and the 23 tokens (the grammar is
additive/modifying, with no removals), and keep a separate 4.3 conformance
artifact/expected file rather than moving the 4.2 gate. The numbers behind it:
0 removed rules/tokens and 0 label flips on shared text mean one parse path can
serve both versions; 21 rules / 29 new-rule alternatives quantifies the flag
surface; 388 false rejects (378 select) is the implementation work before a 4.3
target; +1,316 statements means the 4.2 labelled denominator cannot be reused.

## F. Reproduction

```bash
cd /home/hakim/Projects/ardaproject/dart/rumil-dart
git worktree add /tmp/opencode/rumil-sql-delta-1e2fd8b feat/rumil-sql-spike
cd /tmp/opencode/rumil-sql-delta-1e2fd8b/rumil_sql
printf 'dependency_overrides:\n  rumil:\n    path: ../rumil\n' > pubspec_overrides.yaml
cp -r /tmp/opencode/rumil-sql-audit-1e2fd8b/rumil_sql/.reference/{grammar,inputs,results,analyzer-results,parser-suites,manifest.json} .reference/
dart pub get

dart run tool/fetch_reference.dart --tag=v4.3.0 \
  --commit=98bc0212c94705434471627068f41e374ccab143 --out=.reference-4.3

dart run tool/l0.dart             --reference=.reference-4.3 --out=conformance/out-4.3
dart run tool/oracle.dart         --reference=.reference-4.3 --out=conformance/out-4.3
dart run tool/grammar_matrix.dart --reference=.reference-4.3 --out=conformance/out-4.3

# 4.2 invariants
dart run tool/l0.dart --check
dart run tool/oracle.dart --check
dart run tool/grammar_matrix.dart --check
dart run tool/gate.dart
```

Outputs: `.reference-4.3/manifest.json`, `conformance/out-4.3/l0.json`,
`conformance/out-4.3/oracle.json`, `conformance/out-4.3/oracle-statements.jsonl`,
`conformance/out-4.3/grammar-matrix.json`, and
`conformance/out-4.3/exclusions.json`. The 4.2 outputs stay in
`conformance/out/`; `.reference-4.3/` and `conformance/out-4.3/` are
gitignored.

4.2 invariant evidence: the three `--check` runs match, `tool/gate.dart` is
35 PASS / 0 FAIL, `conformance/expected.json` is byte-identical, and
`git diff 1e2fd8b..HEAD -- rumil_sql/lib` is empty. Tool changes are limited to
`tool/fetch_reference.dart`, `tool/l0.dart`, `tool/oracle.dart`, and
`tool/grammar_matrix.dart`.

4.3 evidence: all three tools exit 0; the five exclusion counts are 2/5/4/9/1
and match on the second oracle run; overlap is 17,838 labelled, 388 false
rejects, 0 false accepts. The 4.3 oracle prints `GATE: FAIL` because it applies
the 4.2 100% threshold; the run exits 0. The 4.2 gate remains the contract.
Matched 17,859 / labelled 17,838 (21 excluded).
