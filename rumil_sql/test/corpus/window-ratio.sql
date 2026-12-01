-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/window-with-aggregates.sql
SELECT col1 AS a, count(*) * 1.0 / sum(count(*)) OVER () AS ratio FROM wwa_data GROUP BY col1 ORDER BY a DESC;
