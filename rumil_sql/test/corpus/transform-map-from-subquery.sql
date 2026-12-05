-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/transform.sql


MAP k / 10 USING 'cat' AS (one) FROM (SELECT 10 AS k)
