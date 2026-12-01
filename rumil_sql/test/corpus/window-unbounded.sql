-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/window_part4.sql
SELECT i,AVG(v) OVER (ORDER BY i ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING)
  FROM (VALUES(1,1),(2,2),(3,NULL),(4,NULL)) t(i,v);
