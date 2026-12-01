-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pivot.sql
SELECT * FROM (
  SELECT earnings, year, s
  FROM courseSales
  JOIN yearsWithComplexTypes ON year = y
)
PIVOT (
  sum(earnings)
  FOR s IN ((1, 'a'), (2, 'b'))
);
