-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-by-filter.sql
SELECT t1.b FROM (SELECT COUNT(b) FILTER (WHERE a >= 2) AS b FROM testData) t1;
