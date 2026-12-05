-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/using-join.sql
SELECT * FROM nt1 left outer join nt2 using (k);
