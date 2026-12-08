-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/qualify.sql


SELECT a
FROM testData2
QUALIFY a = 1
