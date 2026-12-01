-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/count.sql
SELECT count(DISTINCT a), count(DISTINCT 2,3) FROM testData;
