-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/table-aliases.sql
SELECT * FROM testData AS t(col1, col2) WHERE col1 = 1;
