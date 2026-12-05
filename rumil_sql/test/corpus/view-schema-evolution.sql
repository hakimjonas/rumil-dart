-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/parse-query-correctness.sql


-- Views with schema evolution would give incorrect result.
-- The last column would be named 'UNION' on read, but schema evolution
-- would allow the 'a' -> 'UNION' rename on read.

CREATE OR REPLACE VIEW v1 WITH SCHEMA EVOLUTION AS
  SELECT 1, 'a'
  UNION
  SELECT 2, 'b'
  UNION
  SELECT 3, 'c'
  UNION
  SELECT 4, 'd'
