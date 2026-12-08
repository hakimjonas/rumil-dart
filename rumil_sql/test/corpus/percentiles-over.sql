-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/percentiles.sql
SELECT
  percentile(v, 0.5) WITHIN GROUP (ORDER BY v) OVER (PARTITION BY k)
FROM aggr;
