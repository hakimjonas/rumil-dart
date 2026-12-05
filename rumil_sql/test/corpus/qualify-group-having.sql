-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/qualify.sql


SELECT a, SUM(b) AS total
FROM testData2
GROUP BY a
HAVING SUM(b) > 2
QUALIFY ROW_NUMBER() OVER (ORDER BY a DESC) = 1
