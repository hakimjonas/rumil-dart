-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pivot.sql
SELECT * FROM (
  SELECT course, year, earnings, s
  FROM courseSales
  JOIN years ON year = y
)
PIVOT (
  sum(earnings)
  FOR (course, year) IN (('dotNET', 2012), ('Java', 2013))
);
