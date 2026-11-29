-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/null-handling.sql
select a+40, case when b<>0 then 1 else 0 end from t1;
