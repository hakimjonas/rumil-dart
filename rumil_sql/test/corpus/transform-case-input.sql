-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


SELECT TRANSFORM(
  b, a,
  CASE
    WHEN c > 100 THEN 1
    WHEN c < 100 THEN 2
  ELSE 3 END)
  USING 'cat' AS (a, b,  c)
FROM script_trans
WHERE a <= 4
