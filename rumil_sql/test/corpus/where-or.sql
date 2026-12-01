-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/null-handling.sql
select a+120 from t1 where b<10 OR c=1;
