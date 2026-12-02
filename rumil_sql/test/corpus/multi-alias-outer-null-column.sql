-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/generators.sql
SELECT posexplode_outer(array(1, 2)) AS (null, null, column)
