# Corpus

One Spark SQL statement per file. Every file must parse as `Success`, round-trip
exactly through `GreenNodeOps.toSource`, and lower to a non-null AST. The test
that enforces this is `test/corpus_test.dart`.

Each file starts with a `-- Source:` line naming the upstream file. Queries are
copied verbatim except for the attribution line.

## Sources

All queries come from the Apache Spark repository (`apache/spark`), tag
`v4.2.1`, commit `617618396087429b5627a86ce933bb0f5d6645cb`, under
`sql/core/src/test/resources/sql-tests/inputs/`. That directory holds 207
top-level entries (197 `.sql` files and 10 directories) and 350 `.sql` files
recursively.

| Upstream file | Corpus files |
|---|---|
| `limit.sql` | `limit-star.sql`, `limit-expression.sql`, `limit-cast.sql`, `limit-negative.sql` |
| `table-aliases.sql` | `table-alias-star.sql`, `table-alias-subquery.sql`, `table-alias-columns.sql`, `table-alias-subquery-columns.sql` |
| `order-by.sql` | `order-by-grouped.sql`, `order-by-expression.sql`, `order-by-where.sql` |
| `order-by-alias.sql` | `order-by-alias-case.sql`, `order-by-backticked.sql` |
| `having.sql` | `having-aggregate.sql`, `having-grouping-expr.sql`, `having-subquery.sql`, `having-or-null-test.sql` |
| `group-by-ordinal.sql` | `group-by-ordinal.sql`, `group-by-ordinal-alias.sql`, `group-by-ordinal-order.sql`, `group-by-negative.sql`, `group-by-ordinal-cube.sql` |
| `group-analytics.sql` | `group-analytics-cube-function.sql`, `group-analytics-cube-suffix.sql`, `group-analytics-rollup-function.sql`, `group-analytics-rollup-suffix.sql`, `group-analytics-grouping-sets-suffix.sql`, `group-analytics-grouping-sets-nested.sql` |
| `grouping_set.sql` | `grouping-set-empty.sql` |
| `postgreSQL/groupingsets.sql` | `groupingsets-empty.sql` |
| `conditional-functions.sql` | `case-searched.sql` |
| `null-handling.sql` | `case-not-and.sql`, `case-mixed.sql`, `where-or.sql`, `aggregates-multi.sql`, `distinct-select.sql` |
| `count.sql` | `count-distinct-multi.sql`, `count-distinct-args.sql`, `count-distinct-decimal.sql`, `count-empty-args.sql` |
| `bitwise.sql` | `bitwise-group-by.sql`, `bitwise-having.sql`, `bitwise-window.sql` |
| `window-with-aggregates.sql` | `window-ratio.sql` |
| `cast.sql` | `cast-string-int.sql`, `cast-interval.sql`, `cast-timestamp.sql`, `cast-date.sql` |
| `predicate-functions.sql` | `cast-colon-on-null.sql` |
| `literals.sql` | `boolean-literals-case.sql`, `null-literals-case.sql`, `big-integers.sql`, `typed-date-case.sql`, `typed-timestamp-case.sql`, `binary-literal-lowercase.sql`, `binary-literal-unary.sql` |
| `binary.sql` | `binary-literal-empty.sql`, `binary-literal-long.sql` |
| `comparator.sql` | `binary-literal-compare.sql` |
| `string-functions.sql` | `binary-literal-nested.sql` |
| `kllquantiles.sql` | `binary-literal-function.sql` |
| `misc-functions.sql` | `binary-literal-typeof.sql` |
| `operators.sql` | `unary-and-precedence.sql`, `unary-nested-minus.sql`, `division.sql`, `division-by-null.sql` |
| `comments.sql` | `comments-bracketed.sql` |
| `interval.sql` | `interval-multi.sql`, `interval-multi-years.sql`, `interval-range.sql`, `interval-negative.sql`, `interval-day-to-second.sql`, `interval-day.sql` |
| `date.sql` | `typed-date.sql` |
| `time.sql` | `typed-time.sql`, `cast-time-precision.sql`, `cast-time-without-tz.sql` |
| `timestamp.sql` | `typed-timestamp.sql` |
| `timestamp-ntz.sql` | `typed-timestamp-ntz.sql` |
| `timestamp-ltz.sql` | `typed-timestamp-ltz.sql` |
| `inner-join.sql` | `join-inner.sql` |
| `cross-join.sql` | `join-cross.sql`, `join-parenthesized.sql` |
| `join-empty-relation.sql` | `join-left-outer.sql`, `join-right-outer.sql`, `join-full-outer.sql`, `join-semi.sql`, `join-anti.sql` |
| `natural-join.sql` | `join-natural.sql` |
| `using-join.sql` | `join-using.sql` |
| `join-lateral.sql` | `join-lateral.sql` |
| `inline-table.sql` | `inline-table.sql`, `inline-table-no-alias.sql`, `inline-table-rows.sql` |
| `table-valued-functions.sql` | `table-function.sql`, `table-function-alias.sql` |
| `columnresolution-negative.sql` | `join-multiple.sql` |
| `subquery/exists-subquery/exists-count-bug.sql` | `subquery-exists.sql`, `subquery-not-exists.sql`, `subquery-exists-select.sql` |
| `subquery/exists-subquery/exists-in-join-condition.sql` | `subquery-exists-join.sql` |
| `subquery/in-subquery/in-nullability.sql` | `subquery-in.sql`, `subquery-not-in.sql` |
| `subquery/in-subquery/in-null-semantics.sql` | `subquery-in-select.sql` |
| `subquery/in-subquery/in-count-bug.sql` | `subquery-in-expression.sql` |
| `subquery/scalar-subquery/scalar-subquery-group-by.sql` | `subquery-scalar-group-by.sql` |
| `subquery/scalar-subquery/scalar-subquery-count-bug.sql` | `subquery-scalar-select.sql` |
| `subquery/resolution-edge-cases.sql` | `subquery-resolution.sql` |

108 files, 48 upstream sources.

## Exclusions

`hll.sql` has binary literals only inside `INSERT` statements, which are DML and
outside the subset, so it contributes no corpus file.

`limit.sql`'s `SELECT * FROM (SELECT * FROM range(10) LIMIT 5) WHERE id > 3;`
was dropped: `range(10)` is a table-valued function, and the subset's
`relation` rule accepts only a qualified name or a parenthesized query. The
subset also excludes `LIMIT true` / `LIMIT 'a'` (not integers). `LIMIT ALL` and
numeric type suffixes are in scope. The memo lists the remaining exclusions
with counts.
