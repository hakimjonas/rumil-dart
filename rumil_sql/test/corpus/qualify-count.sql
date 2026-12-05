-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/qualify.sql


SELECT a, RANK() OVER (ORDER BY b) AS rank
FROM testData2
QUALIFY COUNT(1) > 1
