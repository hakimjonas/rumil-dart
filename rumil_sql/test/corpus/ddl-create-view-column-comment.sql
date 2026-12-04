-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/double-quoted-identifiers.sql


CREATE TEMPORARY VIEW v(c1 COMMENT 'hello') AS SELECT 1
