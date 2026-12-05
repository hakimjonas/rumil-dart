-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/window.sql
SELECT val, cate, sum(val) OVER(PARTITION BY cate ORDER BY val
RANGE BETWEEN CURRENT ROW AND 1 FOLLOWING) FROM testData ORDER BY cate, val;
