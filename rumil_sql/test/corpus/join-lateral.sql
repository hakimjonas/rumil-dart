-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/join-lateral.sql
SELECT * FROM t1, LATERAL (SELECT c1);
