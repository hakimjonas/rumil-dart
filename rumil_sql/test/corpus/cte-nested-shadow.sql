-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-nested.sql
WITH
  t AS (SELECT 1),
  t2 AS (
    WITH t AS (SELECT 2)
    SELECT * FROM t
  )
SELECT * FROM t2
