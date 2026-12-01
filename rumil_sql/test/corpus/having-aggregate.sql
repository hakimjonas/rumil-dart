-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/having.sql
SELECT k, sum(v) FROM hav GROUP BY k HAVING sum(v) > 2;
