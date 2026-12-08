-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/describe.sql

CREATE TABLE d (a STRING DEFAULT 'default-value', b INT DEFAULT 42) USING parquet COMMENT 'table_comment'
