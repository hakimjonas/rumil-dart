-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/view-schema-evolution.sql


-- EVOLUTION, column list, but no comments
CREATE OR REPLACE VIEW v(a1, a2) WITH SCHEMA TYPE EVOLUTION AS SELECT * FROM t
