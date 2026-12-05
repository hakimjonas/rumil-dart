-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/higher-order-functions.sql
select filter(ys, y -> y > 30) as v from nested;
