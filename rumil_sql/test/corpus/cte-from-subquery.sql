-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-nested.sql
WITH cte_outer AS (
  SELECT 1
)
SELECT * FROM (
  WITH cte_inner AS (
    SELECT * FROM cte_outer
  )
  SELECT * FROM cte_inner
)
