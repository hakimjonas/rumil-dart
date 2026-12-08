-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


-- transform use REDUCE
REDUCE a, b USING 'cat' AS (a, b) FROM t
