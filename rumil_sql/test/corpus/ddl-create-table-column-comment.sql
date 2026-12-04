-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/describe-query.sql
-- Test tables
CREATE table  desc_temp1 (key int COMMENT 'column_comment', val string) USING PARQUET
