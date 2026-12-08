-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pivot.sql
SELECT * FROM (
  SELECT year, course, earnings FROM courseSales
)
PIVOT (
  sum(earnings), avg(earnings)
  FOR course IN ('dotNET', 'Java')
);
