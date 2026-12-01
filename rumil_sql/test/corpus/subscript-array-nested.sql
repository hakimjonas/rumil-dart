-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/array.sql
select a, c[0][0] + c[0][0 + 1] from data;
