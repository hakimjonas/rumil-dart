-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/higher-order-functions.sql
select aggregate(ys, 0, (y, a) -> y + a + x) as v from nested;
