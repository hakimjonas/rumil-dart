-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/unpivot.sql
SELECT * FROM courseEarningsAndSales
UNPIVOT (
  (earnings, sales) FOR year IN ((earnings2012, sales2012) as `2012`, (earnings2013, sales2013) as `2013`, (earnings2014, sales2014) as `2014`)
);
