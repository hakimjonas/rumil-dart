-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/order-by.sql
SELECT 1 + SUM(b) FROM testData ORDER BY SUM(b) + 1;
