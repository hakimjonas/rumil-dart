-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/inline-table.sql


-- aliased expressions without table alias
select * from values (1 as a, 2 as b)
