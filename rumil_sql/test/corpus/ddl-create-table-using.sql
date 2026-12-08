-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/change-column.sql
-- Create the origin table
CREATE TABLE test_change(a INT, b STRING, c INT) using parquet
