-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/table-aliases.sql
SELECT * FROM (SELECT 1 AS a, 1 AS b) t(col1, col2);
