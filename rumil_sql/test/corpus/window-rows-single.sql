-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/window.sql
SELECT val, cate, count(val) OVER(PARTITION BY cate ORDER BY val ROWS CURRENT ROW) FROM testData
ORDER BY cate, val;
