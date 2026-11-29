# Corpus

One Spark SQL statement per file. Every file must parse as `Success`, round-trip
exactly through `GreenNodeOps.toSource`, and lower to a non-null AST. The test
that enforces this is `test/corpus_test.dart`.

Each file starts with a `-- Source:` line naming the upstream file. Queries are
copied verbatim except for the attribution line.

## Sources

All queries come from the Apache Spark repository (`apache/spark`, `master`,
fetched 2026-11-29), under `sql/core/src/test/resources/sql-tests/inputs/`.
That directory holds 232 files in the fetched revision; 243 entries are listed
by the GitHub contents API including subdirectories.

| Upstream file | Corpus files |
|---|---|
| `limit.sql` | `limit-star.sql`, `limit-expression.sql`, `limit-cast.sql`, `limit-negative.sql` |
| `table-aliases.sql` | `table-alias-star.sql`, `table-alias-subquery.sql` |
| `order-by.sql` | `order-by-grouped.sql`, `order-by-expression.sql`, `order-by-where.sql` |
| `order-by-alias.sql` | `order-by-alias-case.sql`, `order-by-backticked.sql` |
| `having.sql` | `having-aggregate.sql`, `having-grouping-expr.sql`, `having-subquery.sql`, `having-or-null-test.sql` |
| `group-by-ordinal.sql` | `group-by-ordinal.sql`, `group-by-ordinal-alias.sql`, `group-by-ordinal-order.sql`, `group-by-negative.sql` |
| `conditional-functions.sql` | `case-searched.sql` |
| `null-handling.sql` | `case-not-and.sql`, `case-mixed.sql`, `where-or.sql`, `aggregates-multi.sql`, `distinct-select.sql` |
| `count.sql` | `count-distinct-multi.sql`, `count-distinct-args.sql`, `count-distinct-decimal.sql`, `count-empty-args.sql` |
| `bitwise.sql` | `bitwise-group-by.sql`, `bitwise-having.sql`, `bitwise-window.sql` |
| `window-with-aggregates.sql` | `window-ratio.sql` |
| `cast.sql` | `cast-string-int.sql` |
| `predicate-functions.sql` | `cast-colon-on-null.sql` |
| `literals.sql` | `boolean-literals-case.sql`, `null-literals-case.sql`, `big-integers.sql` |
| `operators.sql` | `unary-and-precedence.sql`, `unary-nested-minus.sql`, `division.sql`, `division-by-null.sql` |
| `comments.sql` | `comments-bracketed.sql` |

43 files, 16 upstream sources.

## Exclusions

`limit.sql`'s `SELECT * FROM (SELECT * FROM range(10) LIMIT 5) WHERE id > 3;`
was dropped: `range(10)` is a table-valued function, and the subset's
`relation` rule accepts only a qualified name or a parenthesized query. The
subset also excludes `LIMIT ALL`, and `LIMIT true` / `LIMIT 'a'` (not
integers). The memo lists the remaining exclusions with counts.
