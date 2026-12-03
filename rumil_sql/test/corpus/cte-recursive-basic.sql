-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-recursion.sql
WITH RECURSIVE r AS (
  SELECT 0 AS level
  UNION ALL
  SELECT level + 1 FROM r WHERE level < 9
)
SELECT * FROM r
