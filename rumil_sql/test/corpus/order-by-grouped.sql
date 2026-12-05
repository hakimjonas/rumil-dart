-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/order-by.sql
SELECT a FROM testData GROUP BY a, b ORDER BY a;
