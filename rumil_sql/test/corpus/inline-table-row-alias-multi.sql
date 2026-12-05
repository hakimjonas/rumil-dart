-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/inline-table.sql


-- aliased expressions in multi-column rows
select * from values (1 as id, 'a' as name), (2 as id, 'b' as name) as t(a, b)
