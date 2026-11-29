-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/order-by.sql
SELECT a FROM testData GROUP BY a, b ORDER BY a;
