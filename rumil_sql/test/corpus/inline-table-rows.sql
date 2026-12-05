-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/inline-table.sql
select * from values ("one", 1), ("two", 2), ("three", null) as data(a, b);
