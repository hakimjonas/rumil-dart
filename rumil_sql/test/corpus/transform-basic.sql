-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


SELECT TRANSFORM(a)
USING 'cat' AS (a)
FROM t
