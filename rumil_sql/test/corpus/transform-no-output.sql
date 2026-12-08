-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


-- SPARK-32388 handle schema less
SELECT TRANSFORM(a)
USING 'cat'
FROM t
