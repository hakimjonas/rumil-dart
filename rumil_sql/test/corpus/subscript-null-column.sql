-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/extract-value-resolution-edge-cases.sql
SELECT col[0] FROM (SELECT null AS col) t;
