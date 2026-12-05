-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/show-create-table.sql


-- View with default collation.
CREATE VIEW view_SPARK_55372 DEFAULT COLLATION UTF8_LCASE
AS SELECT 'a' AS c1, 'b' COLLATE UTF8_BINARY AS c2, 'c' COLLATE UNICODE_CI AS c3
