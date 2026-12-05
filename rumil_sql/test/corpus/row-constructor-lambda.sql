-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/higher-order-functions.sql
select aggregate(ys, (0 as sum, 0 as n), (acc, x) -> (acc.sum + x, acc.n + 1), acc -> acc.sum / acc.n) as v from nested;
