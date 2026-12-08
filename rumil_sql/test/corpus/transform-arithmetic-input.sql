-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


SELECT TRANSFORM(b, a, c + 1)
  USING 'cat' AS (a, b, c)
FROM script_trans
WHERE a <= 4
