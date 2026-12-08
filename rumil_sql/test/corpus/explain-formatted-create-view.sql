-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/explain.sql

EXPLAIN FORMATTED
  CREATE VIEW explain_view AS
    SELECT key, val FROM explain_temp1
