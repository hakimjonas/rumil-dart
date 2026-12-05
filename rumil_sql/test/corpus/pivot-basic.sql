-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pivot.sql
SELECT * FROM courseSales
PIVOT (
  sum(earnings)
  FOR year IN (2012, 2013)
);
