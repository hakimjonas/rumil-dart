-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/show-create-table.sql



-- tblproperties
CREATE TABLE tbl (a INT, b STRING, c INT) USING parquet
TBLPROPERTIES ('a' = '1', 'password' = 'password')
