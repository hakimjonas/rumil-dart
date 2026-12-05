-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-analytics.sql
SELECT a, b, SUM(b) FROM testData GROUP BY a, b WITH ROLLUP;
