-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/select_distinct.sql
SELECT f1, f1 IS DISTINCT FROM 2 as `not 2` FROM disttable;
