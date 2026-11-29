-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/order-by-alias.sql
SELECT concat_ws(' ', a, b) FROM testData ORDER BY `concat_ws( , a, b)`;
