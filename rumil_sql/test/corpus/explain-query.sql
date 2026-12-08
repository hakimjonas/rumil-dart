-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/explain.sql

EXPLAIN SELECT * FROM t  WHERE v IN (array('a'), null)
