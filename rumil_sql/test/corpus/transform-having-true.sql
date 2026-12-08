-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


SELECT TRANSFORM(1)
  USING 'cat' AS (a)
FROM script_trans
HAVING true
