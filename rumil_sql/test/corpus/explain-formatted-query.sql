-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/explain.sql

EXPLAIN FORMATTED
  SELECT key, max(val)
  FROM   explain_temp1
  WHERE  key > 0
  GROUP  BY key
  ORDER  BY key
