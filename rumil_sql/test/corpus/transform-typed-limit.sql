-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


SELECT TRANSFORM(1, 2)
  USING 'cat' AS (a INT, b INT)
FROM script_trans
LIMIT 1
