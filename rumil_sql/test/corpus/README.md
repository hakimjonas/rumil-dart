# Corpus

One Spark SQL statement per file. Every file must parse as `Success`, round-trip
exactly through `GreenNodeOps.toSource`, and lower to a non-null AST. The test
that enforces this is `test/corpus_test.dart`.

Each file starts with a `-- Source: apache/spark v4.2.1 sql/...` line naming the
upstream file. Queries are copied verbatim except for the attribution line.
The table below lists every corpus file under its upstream source.

## Sources

All queries come from the Apache Spark repository (`apache/spark`), tag
`v4.2.1`, commit `617618396087429b5627a86ce933bb0f5d6645cb`, under
`sql/core/src/test/resources/sql-tests/inputs/`. That directory holds 207
top-level entries (197 `.sql` files and 10 directories) and 350 `.sql` files
recursively.

| Upstream file | Corpus files |
|---|---|
| `core/src/test/resources/sql-tests/inputs/alias-resolution-edge-cases.sql` | `ddl-create-table-columns.sql` |
| `core/src/test/resources/sql-tests/inputs/array.sql` | `complex-array-cast.sql`, `ddl-create-view-as-query.sql`, `complex-array-string.sql`, `set-config-key-value.sql`, `subscript-array.sql`, `subscript-array-literal.sql`, `subscript-array-negative.sql`, `subscript-array-nested.sql` |
| `core/src/test/resources/sql-tests/inputs/binary.sql` | `binary-literal-empty.sql`, `binary-literal-long.sql` |
| `core/src/test/resources/sql-tests/inputs/bitwise.sql` | `bitwise-group-by.sql`, `bitwise-having.sql`, `bitwise-window.sql`, `shift-and-precedence.sql`, `shift-left-associative.sql`, `shift-left.sql`, `shift-precedence-additive.sql`, `shift-right-array.sql`, `shift-right-map.sql`, `shift-right-unsigned-array.sql`, `shift-right-unsigned.sql`, `shift-right.sql` |
| `core/src/test/resources/sql-tests/inputs/cast.sql` | `cast-date.sql`, `cast-interval.sql`, `cast-string-int.sql`, `cast-timestamp.sql`, `describe-function.sql`, `subscript-cast.sql` |
| `core/src/test/resources/sql-tests/inputs/change-column.sql` | `alter-table-change-column.sql`, `alter-table-rename-column.sql`, `ddl-create-table-using.sql`, `ddl-create-view-columns.sql`, `drop-view-dotted.sql`, `view-global-temp.sql` |
| `core/src/test/resources/sql-tests/inputs/charvarchar.sql` | `alter-table-add-columns.sql`, `alter-table-rename-partition.sql`, `alter-table-set-location.sql`, `alter-table-set-serdeproperties.sql`, `alter-view-set-tblproperties.sql`, `alter-view-unset-tblproperties.sql`, `ddl-create-table-as-select.sql`, `ddl-create-table-like.sql`, `ddl-partitioned-typed-columns.sql`, `describe-formatted-column.sql`, `dml-insert-select.sql`, `msck-repair-table.sql` |
| `core/src/test/resources/sql-tests/inputs/collations-basic.sql` | `collate-expression.sql`, `collate-type.sql`, `drop-table-if-exists.sql` |
| `core/src/test/resources/sql-tests/inputs/columnresolution-negative.sql` | `ddl-create-database.sql`, `join-multiple.sql`, `view-temp.sql` |
| `core/src/test/resources/sql-tests/inputs/columnresolution.sql` | `drop-database-cascade.sql`, `use-plain.sql` |
| `core/src/test/resources/sql-tests/inputs/comments.sql` | `comments-bracketed.sql`, `comments-nested.sql` |
| `core/src/test/resources/sql-tests/inputs/comparator.sql` | `binary-literal-compare.sql` |
| `core/src/test/resources/sql-tests/inputs/conditional-functions.sql` | `case-searched.sql` |
| `core/src/test/resources/sql-tests/inputs/count.sql` | `count-distinct-args.sql`, `count-distinct-decimal.sql`, `count-distinct-multi.sql`, `count-empty-args.sql`, `count-multi-expression-distinct.sql`, `count-multi-expression.sql` |
| `core/src/test/resources/sql-tests/inputs/cte-command.sql` | `dml-insert-with-prefix.sql`, `dml-insert-with-query.sql`, `multi-insert-cte.sql` |
| `core/src/test/resources/sql-tests/inputs/cte-nested.sql` | `cte-column-alias-shadow.sql`, `cte-from-subquery.sql`, `cte-in-subquery.sql`, `cte-nested-definition.sql`, `cte-nested-shadow.sql`, `cte-scalar-subquery.sql` |
| `core/src/test/resources/sql-tests/inputs/cte-recursion.sql` | `cte-recursive-basic.sql`, `cte-recursive-column-alias.sql`, `cte-recursive-limit-all.sql`, `cte-recursive-max-level-no-columns.sql`, `cte-recursive-max-level.sql`, `cte-recursive-string.sql`, `multi-insert-recursive-cte.sql` |
| `core/src/test/resources/sql-tests/inputs/cte.sql` | `cte-exists-shadow.sql`, `cte-scalar-self-reference.sql`, `cte-self-reference.sql` |
| `core/src/test/resources/sql-tests/inputs/cross-join.sql` | `join-cross.sql`, `join-parenthesized.sql` |
| `core/src/test/resources/sql-tests/inputs/date.sql` | `typed-date.sql` |
| `core/src/test/resources/sql-tests/inputs/datetime-formatting.sql` | `query-timestamp-utc-offset.sql` |
| `core/src/test/resources/sql-tests/inputs/describe-part-after-analyze.sql` | `analyze-partition-keys.sql`, `analyze-partition-spec.sql`, `dml-insert-partition.sql`, `drop-table-basic.sql` |
| `core/src/test/resources/sql-tests/inputs/describe-query.sql` | `ddl-create-table-column-comment.sql`, `describe-query.sql`, `explain-describe-query.sql` |
| `core/src/test/resources/sql-tests/inputs/describe-table-after-alter-table.sql` | `alter-table-unset-tblproperties.sql` |
| `core/src/test/resources/sql-tests/inputs/describe.sql` | `alter-schema-set-collation.sql`, `alter-table-add-partition.sql`, `alter-table-set-tblproperties.sql`, `ddl-create-schema-default-collation.sql`, `ddl-create-table-column-default.sql`, `ddl-partitioned-as-select.sql`, `ddl-storage-combined.sql`, `ddl-temp-view-datasource-options.sql`, `describe-extended-partition-json.sql`, `describe-relation.sql`, `describe-schema-extended.sql`, `describe-table.sql`, `explain-describe.sql` |
| `core/src/test/resources/sql-tests/inputs/double-quoted-identifiers.sql` | `ddl-create-view-column-comment.sql`, `use-schema-backticked.sql` |
| `core/src/test/resources/sql-tests/inputs/except-all.sql` | `setop-precedence.sql` |
| `core/src/test/resources/sql-tests/inputs/except.sql` | `setop-except.sql`, `setop-minus.sql` |
| `core/src/test/resources/sql-tests/inputs/execute-immediate.sql` | `declare-initializer.sql`, `declare-or-replace.sql`, `declare-typed.sql`, `execute-immediate-plain.sql`, `execute-immediate-variable.sql`, `execute-immediate-using-parenthesized.sql`, `execute-immediate-using-named.sql`, `execute-immediate-into.sql` |
| `core/src/test/resources/sql-tests/inputs/explain-cbo.sql` | `analyze-all-columns.sql`, `explain-cost.sql` |
| `core/src/test/resources/sql-tests/inputs/explain.sql` | `ddl-partitioned-typed.sql`, `explain-extended-insert.sql`, `explain-extended-query.sql`, `explain-formatted-create-view.sql`, `explain-formatted-query.sql`, `explain-query.sql` |
| `core/src/test/resources/sql-tests/inputs/extract.sql` | `extract-abbreviation.sql`, `extract-arithmetic.sql`, `extract-function-source.sql`, `extract-function.sql`, `extract-interval-negative.sql`, `extract-interval.sql`, `extract-not-supported.sql`, `extract-units.sql` |
| `core/src/test/resources/sql-tests/inputs/extract-value-resolution-edge-cases.sql` | `subscript-function.sql`, `subscript-null-column.sql`, `subscript-null-key.sql` |
| `core/src/test/resources/sql-tests/inputs/generators-resolution-edge-cases.sql` | `multi-alias-case-generator.sql`, `multi-alias-column-references.sql`, `multi-alias-group-by.sql`, `multi-alias-having.sql`, `multi-alias-multiple-generators.sql`, `multi-alias-non-generator.sql`, `multi-alias-ordinals.sql`, `multi-alias-shadowing-aggregate.sql`, `multi-alias-shadowing.sql`, `multi-alias-table-column-aggregate.sql`, `multi-alias-table-column.sql` |
| `core/src/test/resources/sql-tests/inputs/generators.sql` | `complex-array-lowercase.sql`, `multi-alias-elem.sql`, `multi-alias-null-column.sql`, `multi-alias-null.sql`, `multi-alias-outer-elem.sql`, `multi-alias-outer-null-column.sql`, `multi-alias-outer-null.sql` |
| `core/src/test/resources/sql-tests/inputs/group-analytics.sql` | `group-analytics-cube-function.sql`, `group-analytics-cube-suffix.sql`, `group-analytics-grouping-sets-nested.sql`, `group-analytics-grouping-sets-suffix.sql`, `group-analytics-rollup-function.sql`, `group-analytics-rollup-suffix.sql` |
| `core/src/test/resources/sql-tests/inputs/group-by-all.sql` | `select-all-column.sql` |
| `core/src/test/resources/sql-tests/inputs/group-by-filter.sql` | `filter-count.sql`, `filter-distinct.sql`, `filter-multiple.sql`, `filter-subquery.sql` |
| `core/src/test/resources/sql-tests/inputs/group-by.sql` | `struct-group-by.sql` |
| `core/src/test/resources/sql-tests/inputs/group-by-ordinal.sql` | `group-by-negative.sql`, `group-by-ordinal-alias.sql`, `group-by-ordinal-cube.sql`, `group-by-ordinal-order.sql`, `group-by-ordinal.sql` |
| `core/src/test/resources/sql-tests/inputs/grouping_set.sql` | `grouping-set-empty.sql` |
| `core/src/test/resources/sql-tests/inputs/having-and-order-by-recursive-type-name-resolution.sql` | `dereference-subscript.sql`, `subscript-group-by.sql` |
| `core/src/test/resources/sql-tests/inputs/having.sql` | `having-aggregate.sql`, `having-grouping-expr.sql`, `having-or-null-test.sql`, `having-subquery.sql` |
| `core/src/test/resources/sql-tests/inputs/higher-order-functions.sql` | `complex-array-function.sql`, `higher-order-aggregate.sql`, `higher-order-exists.sql`, `higher-order-filter.sql`, `higher-order-transform-one.sql`, `higher-order-transform-two.sql`, `row-constructor-lambda.sql` |
| `core/src/test/resources/sql-tests/inputs/identifier-clause.sql` | `alter-schema-set-location.sql`, `alter-schema-set-properties.sql`, `alter-table-alter-column.sql`, `alter-table-drop-column.sql`, `analyze-identifier-name.sql`, `cache-table-as-query.sql`, `cache-table-identifier-name.sql`, `comment-on-schema.sql`, `comment-on-table-dotted-literal.sql`, `comment-on-table.sql`, `ddl-create-schema.sql`, `ddl-create-schema-identifier-name.sql`, `ddl-create-schema-if-not-exists.sql`, `ddl-create-table-identifier-name.sql`, `declare-identifier-name.sql`, `delete-identifier-name.sql`, `describe-schema-identifier-name.sql`, `drop-function-temporary.sql`, `drop-table-identifier.sql`, `function-table.sql`, `identifier-lite-alias.sql`, `identifier-lite-table-function.sql`, `identifier-qualified-bare.sql`, `identifier-qualified-literal.sql`, `inline-table-identifier-alias.sql`, `inline-table-identifier-function-backtick.sql`, `inline-table-identifier-function.sql`, `inline-table-identifier-int.sql`, `inline-table-identifier-multipart.sql`, `inline-table-identifier-using.sql`, `lateral-view-identifier-outer.sql`, `lateral-view-identifier.sql`, `merge-identifier-name.sql`, `query-inline-table-column-alias.sql`, `refresh-function-identifier-name.sql`, `refresh-table-dotted-literal.sql`, `refresh-table-identifier-name.sql`, `show-current-schema.sql`, `show-partitions-identifier-name.sql`, `replace-table-identifier-name.sql`, `repair-identifier-name.sql`, `truncate-identifier-name.sql`, `uncache-table-identifier-name.sql`, `unpivot-identifier-aliases.sql`, `unpivot-multi-identifier-aliases.sql`, `update-identifier-name.sql`, `use-identifier-name.sql`, `use-schema-identifier-name.sql`, `use-schema.sql`, `view-identifier-name.sql`, `window-identifier-def.sql`, `window-identifier-over.sql` |
| `core/src/test/resources/sql-tests/inputs/ilike-all.sql` | `ilike-all.sql` |
| `core/src/test/resources/sql-tests/inputs/ilike-any.sql` | `ilike-any.sql` |
| `core/src/test/resources/sql-tests/inputs/ilike.sql` | `ilike-escape.sql`, `ilike-plain.sql` |
| `core/src/test/resources/sql-tests/inputs/inline-table.sql` | `inline-table-no-alias.sql`, `inline-table-row-alias-multi.sql`, `inline-table-row-alias-no-table.sql`, `inline-table-row-alias-timestamp.sql`, `inline-table-row-alias.sql`, `inline-table-rows.sql`, `inline-table.sql` |
| `core/src/test/resources/sql-tests/inputs/inner-join.sql` | `join-inner.sql` |
| `core/src/test/resources/sql-tests/inputs/intersect-all.sql` | `setop-intersect.sql` |
| `core/src/test/resources/sql-tests/inputs/interval.sql` | `interval-day-to-second.sql`, `interval-day.sql`, `interval-multi-years.sql`, `interval-multi.sql`, `interval-negative-day-time.sql`, `interval-negative-year-month.sql`, `interval-null-multiply-seconds.sql`, `interval-negative.sql`, `interval-positive-day-time.sql`, `interval-positive-year-month.sql`, `interval-range.sql`, `interval-seconds-divide-null.sql`, `interval-seconds-divide-zero.sql`, `interval-seconds-multiply-null.sql`, `interval-string-multi.sql`, `interval-string-typed-multi.sql`, `interval-string-typed-year-month.sql`, `interval-string-year-month.sql`, `interval-whitespace-inner.sql`, `interval-whitespace-leading.sql`, `interval-whitespace-tabs.sql` |
| `core/src/test/resources/sql-tests/inputs/join-empty-relation.sql` | `join-anti.sql`, `join-full-outer.sql`, `join-left-outer.sql`, `join-right-outer.sql`, `join-semi.sql` |
| `core/src/test/resources/sql-tests/inputs/join-lateral.sql` | `join-lateral.sql` |
| `core/src/test/resources/sql-tests/inputs/join-nearest-by.sql` | `explain-nearest.sql`, `nearest-approx-distance-k2.sql`, `nearest-approx-distance-rand-k2.sql`, `nearest-approx-rand-subquery.sql`, `nearest-approx-similarity-k1.sql`, `nearest-approx-similarity-star.sql`, `nearest-cross-join-enabled.sql`, `nearest-exact-rand-subquery.sql`, `nearest-exact-similarity-default.sql`, `nearest-inner-distance.sql`, `nearest-inner-subquery.sql`, `nearest-left-outer-star.sql`, `nearest-left-outer-subquery.sql`, `nearest-map-ranking.sql`, `nearest-self-join.sql`, `nearest-tied-products.sql` |
| `core/src/test/resources/sql-tests/inputs/kllquantiles.sql` | `binary-literal-function.sql` |
| `core/src/test/resources/sql-tests/inputs/like-all.sql` | `like-all.sql` |
| `core/src/test/resources/sql-tests/inputs/like-any.sql` | `like-any.sql` |
| `core/src/test/resources/sql-tests/inputs/limit.sql` | `limit-cast.sql`, `limit-expression.sql`, `limit-negative.sql`, `limit-star.sql`, `tablesample-negative-rows.sql` |
| `core/src/test/resources/sql-tests/inputs/listagg.sql` | `listagg-basic.sql`, `listagg-desc.sql`, `listagg-distinct.sql`, `listagg-nulls-first.sql`, `listagg-over.sql` |
| `core/src/test/resources/sql-tests/inputs/literals.sql` | `adjacent-strings-mixed.sql`, `adjacent-strings-quotes-1.sql`, `adjacent-strings-quotes-2.sql`, `big-integers.sql`, `binary-literal-lowercase.sql`, `binary-literal-unary.sql`, `boolean-literals-case.sql`, `interval-positive-day.sql`, `null-literals-case.sql`, `typed-date-case.sql`, `typed-timestamp-case.sql` |
| `core/src/test/resources/sql-tests/inputs/metadata_column_resolution.sql` | `ddl-create-database-if-not-exists.sql` |
| `core/src/test/resources/sql-tests/inputs/misc-functions.sql` | `binary-literal-typeof.sql`, `interval-typeof.sql` |
| `core/src/test/resources/sql-tests/inputs/mode.sql` | `mode-named-window.sql`, `mode-within.sql` |
| `core/src/test/resources/sql-tests/inputs/named-function-arguments.sql` | `named-arguments-mask.sql` |
| `core/src/test/resources/sql-tests/inputs/natural-join.sql` | `join-natural.sql` |
| `core/src/test/resources/sql-tests/inputs/null-handling.sql` | `aggregates-multi.sql`, `case-mixed.sql`, `case-not-and.sql`, `distinct-select.sql`, `simple-case-null-1.sql`, `simple-case-null-2.sql`, `where-or.sql` |
| `core/src/test/resources/sql-tests/inputs/operators.sql` | `division-by-null.sql`, `division.sql`, `unary-and-precedence.sql`, `unary-nested-minus.sql` |
| `core/src/test/resources/sql-tests/inputs/order-by-alias.sql` | `order-by-alias-case.sql`, `order-by-backticked.sql` |
| `core/src/test/resources/sql-tests/inputs/order-by-nulls-ordering.sql` | `order-by-nulls-last.sql`, `window-nulls-frame.sql` |
| `core/src/test/resources/sql-tests/inputs/order-by-ordinal.sql` | `sort-by-ordinal.sql`, `sort-by-zero.sql` |
| `core/src/test/resources/sql-tests/inputs/order-by.sql` | `order-by-expression.sql`, `order-by-grouped.sql`, `order-by-where.sql` |
| `core/src/test/resources/sql-tests/inputs/parse-query-correctness.sql` | `view-schema-evolution.sql` |
| `core/src/test/resources/sql-tests/inputs/percentiles.sql` | `percentiles-frame.sql`, `percentiles-over.sql`, `percentiles-within.sql` |
| `core/src/test/resources/sql-tests/inputs/pipe-operators.sql` | `dereference-paren-pipe.sql`, `from-basic.sql`, `from-comma-relations.sql`, `from-join.sql`, `from-lateral-view.sql`, `from-pipe-alias.sql`, `from-pipe-chain.sql`, `from-pipe-complex.sql`, `from-pipe-extend.sql`, `from-pipe-query.sql`, `from-pipe-select.sql`, `from-pipe-with.sql`, `from-struct-alias.sql`, `from-struct-field.sql`, `from-values.sql`, `cluster-by-pipe.sql`, `pipe-aggregate-group-by.sql`, `pipe-aggregate.sql`, `pipe-alias.sql`, `pipe-join.sql`, `pipe-mixed.sql`, `pipe-order-limit.sql`, `pipe-pivot.sql`, `pipe-select-two-windows.sql`, `pipe-select.sql`, `pipe-set-drop.sql`, `distribute-by-after-select.sql`, `distribute-by-pipe.sql`, `pipe-set-operation.sql`, `pipe-unpivot-include-nulls.sql`, `pipe-unpivot.sql`, `pipe-where-extend.sql`, `sort-distribute-by-pipe.sql`, `tablesample-bucket-repeatable.sql`, `tablesample-chain.sql`, `tablesample-join-repeatable.sql`, `tablesample-negative-rows-pipe.sql`, `tablesample-percent-repeatable.sql`, `tablesample-rows-attribute.sql`, `tablesample-rows-repeatable.sql`, `window-pipe.sql` |
| `core/src/test/resources/sql-tests/inputs/pivot.sql` | `pivot-aggregates.sql`, `pivot-basic.sql`, `pivot-struct-values.sql`, `pivot-tuple.sql`, `pivot-value-aliases.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/aggregates_part2.sql` | `lateral-view-subquery.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/boolean.sql` | `predicate-is-not-false.sql`, `predicate-is-true.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/case.sql` | `simple-case-divide.sql`, `simple-case-nested.sql`, `simple-case-string.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/create_view.sql` | `alter-table-add-column.sql`, `alter-table-rename.sql`, `ddl-create-view-or-replace.sql`, `drop-schema-cascade.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/groupingsets.sql` | `ddl-create-table-block-comment.sql`, `groupingsets-empty.sql`, `predicate-having-distinct.sql`, `simple-case-grouping.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/insert.sql` | `dml-insert-values.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/join.sql` | `ddl-temp-view-datasource-columns.sql`, `ddl-temp-view-datasource-or-replace.sql`, `parenthesized-join-subquery.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/numeric.sql` | `truncate-table.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/select_distinct.sql` | `predicate-is-distinct.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/strings.sql` | `adjacent-strings-comment.sql`, `adjacent-strings-continuation.sql`, `overlay-basic.sql`, `overlay-for-four.sql`, `overlay-for-zero.sql`, `overlay-yabadoo.sql`, `position-4.sql`, `position-5.sql`, `substring-from-for.sql`, `substring-from.sql`, `trim-binary.sql`, `trim-both-x.sql`, `trim-both.sql`, `trim-leading.sql`, `trim-trailing.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/window_part1.sql` | `window-named-definition.sql`, `window-over-name.sql` |
| `core/src/test/resources/sql-tests/inputs/postgreSQL/window_part4.sql` | `window-unbounded.sql` |
| `core/src/test/resources/sql-tests/inputs/qualify.sql` | `qualify-count.sql`, `qualify-group-alias.sql`, `qualify-group-having.sql`, `qualify-rank-alias.sql`, `qualify-rank-window.sql`, `qualify-simple.sql`, `qualify-subquery.sql` |
| `core/src/test/resources/sql-tests/inputs/predicate-functions.sql` | `cast-colon-on-null.sql`, `predicate-bang.sql` |
| `core/src/test/resources/sql-tests/inputs/selectExcept.sql` | `in-wildcard-select.sql`, `in-wildcard-where.sql`, `parenthesized-star.sql`, `star-except-qualified.sql`, `star-except.sql` |
| `core/src/test/resources/sql-tests/inputs/show-create-table.sql` | `ddl-bucketed.sql`, `ddl-create-table-default-collation.sql`, `ddl-create-table-location.sql`, `ddl-create-table-tblproperties.sql`, `ddl-options.sql`, `show-create-table.sql`, `view-default-collation.sql` |
| `core/src/test/resources/sql-tests/inputs/show-tables.sql` | `ddl-partitioned-basic.sql`, `ddl-temp-view-datasource-column.sql`, `show-table-extended.sql`, `show-tables.sql` |
| `core/src/test/resources/sql-tests/inputs/show-tblproperties.sql` | `show-tblproperties.sql`, `view-tblproperties.sql` |
| `core/src/test/resources/sql-tests/inputs/show-views.sql` | `show-views.sql` |
| `core/src/test/resources/sql-tests/inputs/show_columns.sql` | `show-columns.sql`, `use-lowercase.sql` |
| `core/src/test/resources/sql-tests/inputs/sql-compatibility-functions.sql` | `lowercase-suffix-ifnull.sql`, `lowercase-suffix-nullif.sql`, `lowercase-suffix-nvl.sql`, `lowercase-suffix-nvl2.sql` |
| `core/src/test/resources/sql-tests/inputs/sql-path.sql` | `function-dotted-name.sql`, `reset-config-key.sql`, `set-path.sql`, `use-dotted.sql` |
| `core/src/test/resources/sql-tests/inputs/sql-session-variables.sql` | `declare-complex-type.sql`, `declare-default.sql`, `declare-dotted-name.sql`, `declare-name-list-default.sql`, `declare-name-list.sql`, `declare-or-replace-variable.sql`, `declare-var.sql`, `declare-variable.sql`, `drop-var.sql`, `set-var.sql`, `set-variable-multi.sql`, `set-variable-row.sql`, `set-variable.sql` |
| `core/src/test/resources/sql-tests/inputs/sql-udf-name-precedence.sql` | `drop-variable.sql`, `function-temporary.sql` |
| `core/src/test/resources/sql-tests/inputs/sql-udf.sql` | `drop-function-if-exists.sql`, `function-contains-sql.sql`, `function-default.sql`, `function-reads-sql-data.sql`, `function-scalar.sql`, `function-table-inferred.sql`, `lateral-view-udf-generator.sql` |
| `core/src/test/resources/sql-tests/inputs/st-functions.sql` | `complex-geography-any.sql`, `complex-geography-srid.sql`, `complex-geometry-any.sql`, `complex-geometry-srid.sql` |
| `core/src/test/resources/sql-tests/inputs/struct.sql` | `struct-aliases.sql`, `struct-append-column.sql`, `struct-dereference-alias.sql`, `struct-lca-from-group-by.sql`, `struct-lca-from.sql`, `struct-lca-group-by.sql`, `struct-lca.sql`, `struct-max-group-by.sql`, `struct-prepend-column.sql` |
| `core/src/test/resources/sql-tests/inputs/string-functions.sql` | `binary-literal-nested.sql`, `position-function.sql`, `substr-from-5.sql`, `substr-from-for.sql`, `substr-from-negative.sql`, `substring-from-5.sql`, `substring-from-for-1.sql`, `substring-from-negative.sql`, `trim-both-x-short.sql`, `trim-both-xyz.sql`, `trim-leading-xy.sql`, `trim-leading-xyz-both.sql`, `trim-leading-xyz.sql`, `trim-trailing-xy.sql`, `trim-trailing-xyz-both.sql`, `trim-trailing-xyz.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/exists-subquery/exists-count-bug.sql` | `subquery-exists-select.sql`, `subquery-exists.sql`, `subquery-not-exists.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/exists-subquery/exists-cte.sql` | `cte-exists-join.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/exists-subquery/exists-in-join-condition.sql` | `subquery-exists-join.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/in-subquery/in-count-bug.sql` | `subquery-in-expression.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/in-subquery/in-null-semantics.sql` | `reset-lowercase.sql`, `subquery-in-select.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/in-subquery/in-nullability.sql` | `subquery-in.sql`, `subquery-not-in.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/resolution-edge-cases.sql` | `subquery-resolution.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/scalar-subquery/scalar-subquery-count-bug.sql` | `subquery-scalar-select.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/scalar-subquery/scalar-subquery-group-by.sql` | `subquery-scalar-group-by.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/subquery-in-from.sql` | `from-subquery-alias-as.sql`, `from-subquery-alias.sql`, `from-subquery-no-alias.sql` |
| `core/src/test/resources/sql-tests/inputs/subquery/subquery-nested-data.sql` | `reset-optimizer-key.sql`, `subscript-subquery.sql` |
| `core/src/test/resources/sql-tests/inputs/table-aliases.sql` | `table-alias-columns.sql`, `table-alias-star.sql`, `table-alias-subquery-columns.sql`, `table-alias-subquery.sql` |
| `core/src/test/resources/sql-tests/inputs/table-valued-functions.sql` | `table-function-alias.sql`, `table-function.sql` |
| `core/src/test/resources/sql-tests/inputs/time.sql` | `cast-time-precision.sql`, `cast-time-without-tz.sql`, `typed-time.sql` |
| `core/src/test/resources/sql-tests/inputs/transform.sql` | `from-map-body.sql`, `from-transform-cluster.sql`, `from-transform-order.sql`, `from-transform-select.sql`, `from-transform-subquery.sql`, `lateral-view-transform.sql`, `transform-aggregate.sql`, `transform-arithmetic-input.sql`, `transform-basic.sql`, `transform-case-input.sql`, `transform-cast-input.sql`, `transform-char-varchar.sql`, `transform-cte.sql`, `transform-filter-input.sql`, `transform-group-by.sql`, `transform-group-by-second.sql`, `transform-having-one.sql`, `transform-having-true.sql`, `transform-having-true-legacy.sql`, `transform-having-zero.sql`, `transform-literal-inputs.sql`, `transform-map.sql`, `transform-map-from-subquery.sql`, `transform-no-output.sql`, `transform-reduce.sql`, `transform-return-types.sql`, `transform-row-format-both.sql`, `transform-row-format-input-only.sql`, `transform-row-format-null-marker.sql`, `transform-row-format-null-newline.sql`, `transform-row-format-output-lines-only.sql`, `transform-row-format-output-one.sql`, `transform-row-format-typed-subquery.sql`, `transform-row-format-wrong-types.sql`, `transform-star-input.sql`, `transform-string-output.sql`, `transform-three-args.sql`, `transform-two-args.sql`, `transform-typed-limit.sql`, `transform-typed-output.sql`, `transform-window.sql` |
| `core/src/test/resources/sql-tests/inputs/timestamp-ltz.sql` | `typed-timestamp-ltz.sql` |
| `core/src/test/resources/sql-tests/inputs/timestamp-ntz.sql` | `typed-timestamp-ntz.sql` |
| `core/src/test/resources/sql-tests/inputs/timestamp.sql` | `lowercase-suffix-timestamp-seconds.sql`, `lowercase-suffix-timestamp-truncate.sql`, `typed-timestamp.sql` |
| `core/src/test/resources/sql-tests/inputs/timezone.sql` | `set-time-zone-interval.sql`, `set-time-zone-local.sql`, `set-time-zone-string.sql` |
| `core/src/test/resources/sql-tests/inputs/try_cast.sql` | `try-cast-abc-boolean.sql`, `try-cast-abc-int.sql`, `try-cast-abc-interval.sql`, `try-cast-abc-long.sql`, `try-cast-above-max-int.sql`, `try-cast-above-max-long.sql`, `try-cast-below-min-int.sql`, `try-cast-below-min-long.sql`, `try-cast-date.sql`, `try-cast-decimal-int.sql`, `try-cast-decimal-long.sql`, `try-cast-empty-int.sql`, `try-cast-empty-long.sql`, `try-cast-false-boolean.sql`, `try-cast-invalid-date.sql`, `try-cast-invalid-timestamp.sql`, `try-cast-max-int.sql`, `try-cast-max-long.sql`, `try-cast-min-int.sql`, `try-cast-min-long.sql`, `try-cast-negative-int-truncate.sql`, `try-cast-negative-long-truncate.sql`, `try-cast-null-int.sql`, `try-cast-null-long.sql`, `try-cast-string-int-truncate.sql`, `try-cast-string-interval.sql`, `try-cast-string-long-truncate.sql`, `try-cast-timestamp.sql`, `try-cast-true-boolean.sql` |
| `core/src/test/resources/sql-tests/inputs/typeCoercion/native/mapZipWith.sql` | `map-zip-with-three-params.sql` |
| `core/src/test/resources/sql-tests/inputs/typeCoercion/native/stringCastAndExpressions.sql` | `complex-cast-array.sql`, `complex-cast-map.sql`, `complex-cast-struct.sql` |
| `core/src/test/resources/sql-tests/inputs/typeCoercion/native/windowFrameCoercion.sql` | `window-type-coercion.sql` |
| `core/src/test/resources/sql-tests/inputs/udaf/udaf.sql` | `function-class.sql` |
| `core/src/test/resources/sql-tests/inputs/udf/postgreSQL/udf-aggregates_part2.sql` | `lateral-view-udf-aggregate.sql` |
| `core/src/test/resources/sql-tests/inputs/udf/postgreSQL/udf-case.sql` | `simple-case-udf-divide.sql`, `simple-case-udf-nested.sql`, `simple-case-udf-string.sql` |
| `core/src/test/resources/sql-tests/inputs/udf/udf-count.sql` | `count-multi-expression-udf-distinct.sql`, `count-multi-expression-udf.sql` |
| `core/src/test/resources/sql-tests/inputs/udf/postgreSQL/udf-join.sql` | `parenthesized-join-subquery-udf.sql` |
| `core/src/test/resources/sql-tests/inputs/udf/udf-pivot.sql` | `pivot-udf.sql` |
| `core/src/test/resources/sql-tests/inputs/udtf/udtf.sql` | `named-arguments-udtf-duplicate.sql`, `udtf-partition-order-lateral.sql`, `udtf-partition-order-partition.sql`, `udtf-partition-order-single-partition.sql`, `udtf-single-partition-lateral.sql`, `udtf-single-partition-partition.sql`, `udtf-single-partition-with-single.sql`, `udtf-table-partition-order-desc.sql`, `udtf-table-partition-order-lateral.sql`, `udtf-table-partition-order.sql`, `udtf-table-single-partition.sql` |
| `core/src/test/resources/sql-tests/inputs/union.sql` | `setop-organization.sql`, `setop-parentheses.sql`, `setop-union.sql` |
| `core/src/test/resources/sql-tests/inputs/unpivot.sql` | `unpivot-column-aliases.sql`, `unpivot-include-nulls.sql`, `unpivot-multi-aliases.sql`, `unpivot-multi.sql`, `unpivot-single.sql` |
| `core/src/test/resources/sql-tests/inputs/using-join.sql` | `join-using.sql` |
| `core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql` | `semi-structured-backtick.sql`, `semi-structured-bare.sql`, `semi-structured-bracket-index.sql`, `semi-structured-bracket-string.sql`, `semi-structured-cast.sql`, `semi-structured-coalesce.sql`, `semi-structured-dot.sql`, `semi-structured-dotted-field.sql`, `semi-structured-index-field.sql`, `semi-structured-special-key.sql`, `semi-structured-tags.sql`, `semi-structured-typeof.sql`, `complex-variant-array.sql` |
| `core/src/test/resources/sql-tests/inputs/variant/named-function-arguments.sql` | `named-arguments-variant.sql` |
| `core/src/test/resources/sql-tests/inputs/view-schema-binding-config.sql` | `set-config-key.sql` |
| `core/src/test/resources/sql-tests/inputs/view-schema-binding.sql` | `alter-view-schema.sql`, `view-schema-binding.sql` |
| `core/src/test/resources/sql-tests/inputs/view-schema-compensation.sql` | `view-schema-compensation.sql` |
| `core/src/test/resources/sql-tests/inputs/view-schema-evolution.sql` | `view-schema-type-evolution.sql` |
| `core/src/test/resources/sql-tests/inputs/view-with-default-collation.sql` | `alter-view-query.sql` |
| `core/src/test/resources/sql-tests/inputs/window-with-aggregates.sql` | `window-ratio.sql` |
| `core/src/test/resources/sql-tests/inputs/window.sql` | `window-ignore-nulls-lead-lag.sql`, `window-ignore-nulls-range-2.sql`, `window-ignore-nulls-range-current.sql`, `window-ignore-nulls-range-unbounded-both.sql`, `window-ignore-nulls-range-unbounded.sql`, `window-ignore-nulls-rows-1-following.sql`, `window-ignore-nulls-rows-2.sql`, `window-ignore-nulls-rows-unbounded-both.sql`, `window-ignore-nulls-rows-unbounded.sql`, `window-range-between.sql`, `window-rows-single.sql` |

697 files, 146 upstream sources.

## Exclusions

`hll.sql` has binary literals only inside `INSERT` statements, which are DML and
outside the subset, so it contributes no corpus file.

The window `ORDER BY ... NULLS FIRST` examples in `order-by-nulls-ordering.sql`
also carry a `ROWS BETWEEN` window frame, which is out of scope. The shared
sort-item NULLS ordering is covered by unit tests and the query-level corpus
sample instead.

`limit.sql`'s `SELECT * FROM (SELECT * FROM range(10) LIMIT 5) WHERE id > 3;`
was dropped: `range(10)` is a table-valued function, and the subset's
`relation` rule accepts only a qualified name or a parenthesized query. The
subset also excludes `LIMIT true` / `LIMIT 'a'` (not integers). `LIMIT ALL` and
numeric type suffixes are in scope. The memo lists the remaining exclusions
with counts.
