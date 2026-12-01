-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/mode.sql
SELECT
  mode() WITHIN GROUP (ORDER BY salary),
  mode() WITHIN GROUP (ORDER BY salary DESC)
FROM basic_pays;
