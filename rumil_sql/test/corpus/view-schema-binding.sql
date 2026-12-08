-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/view-schema-binding.sql

CREATE OR REPLACE VIEW v WITH SCHEMA BINDING AS SELECT * FROM t
