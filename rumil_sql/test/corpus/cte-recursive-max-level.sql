-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-recursion.sql
WITH RECURSIVE r(level) MAX RECURSION LEVEL 35 AS (
  VALUES 0
  UNION ALL
  SELECT level + 1 FROM r WHERE level < 30
  )
SELECT * FROM r
