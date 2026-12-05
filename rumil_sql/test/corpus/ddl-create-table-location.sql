-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/show-create-table.sql



-- location
CREATE TABLE tbl (a INT, b STRING, c INT) USING parquet
LOCATION '/path/to/table'
