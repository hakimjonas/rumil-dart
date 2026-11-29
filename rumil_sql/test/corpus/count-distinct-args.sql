-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/count.sql
SELECT count(DISTINCT a), count(DISTINCT 2,3) FROM testData;
