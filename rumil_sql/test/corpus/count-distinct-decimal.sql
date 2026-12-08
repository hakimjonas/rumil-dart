-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/count.sql
SELECT count(distinct 0.8), percentile_approx(distinct a, 0.8) FROM testData;
