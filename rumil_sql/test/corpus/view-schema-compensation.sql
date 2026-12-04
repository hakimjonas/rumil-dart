-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/view-schema-compensation.sql

CREATE OR REPLACE VIEW v WITH SCHEMA COMPENSATION AS SELECT * FROM t
