-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-nested.sql
WITH t as (
  WITH t2 AS (SELECT 1)
  SELECT * FROM t2
)
SELECT * FROM t
