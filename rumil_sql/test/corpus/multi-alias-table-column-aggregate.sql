-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/generators-resolution-edge-cases.sql
SELECT posexplode(array('x', 'y')) as (pos, val), pos, val, count(*) FROM (VALUES (42)) AS t(pos) GROUP BY pos
