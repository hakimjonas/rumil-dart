-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/null-handling.sql
select a+30, case c when b then 1 else 0 end from t1
