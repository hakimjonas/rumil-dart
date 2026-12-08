-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/inline-table.sql


-- aliased expressions in multi-column rows with current_timestamp (non-foldable)
select a from (values (1 as id, current_timestamp() as ts), (2 as id, current_timestamp() as ts)) as t(a, b)
