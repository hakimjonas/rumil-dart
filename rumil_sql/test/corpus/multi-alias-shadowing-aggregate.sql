-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/generators-resolution-edge-cases.sql
SELECT 1 as pos, posexplode(array('x', 'y')) as (pos, val), pos * 10, count(*)
