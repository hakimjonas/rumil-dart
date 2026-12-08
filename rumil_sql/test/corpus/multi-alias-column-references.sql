-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/generators-resolution-edge-cases.sql
SELECT id, posexplode(arr) AS (index, value), index, value
FROM (VALUES (42, array('a', 'b', 'c')), (42, array('t'))) AS t(id, arr)
