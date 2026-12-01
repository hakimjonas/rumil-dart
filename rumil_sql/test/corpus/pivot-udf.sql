-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udf/udf-pivot.sql
SELECT * FROM courseSales
PIVOT (
  udf(sum(earnings))
  FOR year IN (2012, 2013)
);
