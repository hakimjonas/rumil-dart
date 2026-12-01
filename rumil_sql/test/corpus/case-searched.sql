-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/conditional-functions.sql
SELECT case when c2 >= 0 then 1 else 1/0 end from conditional_t;
