-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/array.sql
select a, b[0], b[0] + b[1] from data;
