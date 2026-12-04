-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/qualify.sql


SELECT a, SUM(b) AS total, ROW_NUMBER() OVER (ORDER BY a) AS rn
FROM testData2
GROUP BY a
QUALIFY total > 1
ORDER BY a
