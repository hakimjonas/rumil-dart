-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/resolution-edge-cases.sql
SELECT col1 FROM t2 GROUP BY col1 IN (SELECT col1 FROM t2), col1 ORDER BY col1 IN (SELECT col1 FROM t2);
