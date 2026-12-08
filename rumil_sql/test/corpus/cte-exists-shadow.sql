-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte.sql
WITH cte AS (
  SELECT
    *
  FROM
    VALUES (1)
  WHERE EXISTS (
    WITH cte AS (SELECT 1)
    SELECT * FROM cte
  )
  UNION ALL (
    SELECT
      *
    FROM
      VALUES (1)
    WHERE EXISTS (
      WITH cte AS (SELECT 1)
      SELECT * FROM cte
    )
  )
)
SELECT * FROM cte
