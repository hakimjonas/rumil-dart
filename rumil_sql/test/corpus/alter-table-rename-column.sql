-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/change-column.sql



-- Change column name (not supported on v1 table)
ALTER TABLE test_change RENAME COLUMN a TO a1
