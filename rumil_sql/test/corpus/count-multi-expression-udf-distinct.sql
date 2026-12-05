-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udf/udf-count.sql


-- distinct count with multiple expressions
SELECT
  udf(count(DISTINCT a, b)), udf(count(DISTINCT b, a)), udf(count(DISTINCT *)), udf(count(DISTINCT testData.*, testData.*))
FROM testData
