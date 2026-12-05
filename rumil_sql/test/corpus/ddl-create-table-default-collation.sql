-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/show-create-table.sql

CREATE TABLE tbl (c1 STRING, c2 STRING COLLATE UTF8_BINARY, c3 STRING COLLATE UNICODE_CI)
 DEFAULT COLLATION UTF8_LCASE
