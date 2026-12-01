-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/groupingsets.sql
select a, b, sum(v), count(*) from gstest_empty group by grouping sets ((a,b),());
