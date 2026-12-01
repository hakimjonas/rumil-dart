-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/higher-order-functions.sql
select transform(ys, (y, i) -> y + i) as v from nested;
