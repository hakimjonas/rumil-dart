-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/group-analytics.sql
SELECT a, b, count(1) FROM testData GROUP BY a, GROUPING SETS((a, b), GROUPING SETS(ROLLUP(a, b)));
