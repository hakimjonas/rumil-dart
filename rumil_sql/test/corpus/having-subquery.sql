-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/having.sql
SELECT MIN(t.v) FROM (SELECT * FROM hav WHERE v > 0) t HAVING(COUNT(1) > 0);
