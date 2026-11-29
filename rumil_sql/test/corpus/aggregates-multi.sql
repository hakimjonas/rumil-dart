-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/null-handling.sql
select count(*), count(b), sum(b), avg(b), min(b), max(b) from t1;
