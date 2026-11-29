-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/having.sql
SELECT count(k) FROM hav GROUP BY v + 1 HAVING v + 1 = 2;
