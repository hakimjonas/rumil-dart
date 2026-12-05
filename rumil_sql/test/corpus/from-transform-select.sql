-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


FROM(
  SELECT TRANSFORM(a, SUM(b))
    USING 'cat' AS (`a` INT, b STRING)
  FROM script_trans
  GROUP BY a
) t
SELECT (b + 1) AS result
ORDER BY result
