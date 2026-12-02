-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-by.sql
SELECT count(1) FROM testData GROUP BY struct(a + 0.1 AS aa)
