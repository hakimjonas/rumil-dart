-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/subquery-in-from.sql


FROM (SELECT * FROM testData WHERE key = 1) AS t SELECT *
