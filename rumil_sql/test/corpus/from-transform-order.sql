-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


FROM (
  SELECT TRANSFORM(a, b)
    USING 'cat' AS (a, b)
  FROM complex_trans
  ORDER BY a
) map_output
SELECT TRANSFORM(a, b)
  USING 'cat' AS (a, b)
