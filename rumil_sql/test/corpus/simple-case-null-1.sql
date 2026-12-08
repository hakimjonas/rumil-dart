-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/null-handling.sql
select a+20, case b when c then 1 else 0 end from t1
