-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/qualify.sql


SELECT a, total
FROM (
  SELECT a, SUM(b) AS total
  FROM testData2
  GROUP BY a
) t
QUALIFY ROW_NUMBER() OVER (ORDER BY a) = 1 AND total > 1
