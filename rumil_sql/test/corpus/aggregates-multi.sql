-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/null-handling.sql
select count(*), count(b), sum(b), avg(b), min(b), max(b) from t1;
