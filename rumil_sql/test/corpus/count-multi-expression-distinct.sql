-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/count.sql


-- distinct count with multiple expressions
SELECT
  count(DISTINCT a, b), count(DISTINCT b, a), count(DISTINCT *), count(DISTINCT testData.*, testData.*)
FROM testData
