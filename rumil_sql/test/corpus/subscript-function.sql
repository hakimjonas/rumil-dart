-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/extract-value-resolution-edge-cases.sql
SELECT split(col1, '-')[1] AS a FROM VALUES('a-b') ORDER BY split(col1, '-')[1];
