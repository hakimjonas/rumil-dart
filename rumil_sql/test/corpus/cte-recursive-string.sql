-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-recursion.sql
WITH RECURSIVE r(c) AS (
  SELECT 'a'
  UNION ALL
  SELECT c || char(ascii(substr(c, -1)) + 1) FROM r WHERE LENGTH(c) < 10
)
SELECT * FROM r
