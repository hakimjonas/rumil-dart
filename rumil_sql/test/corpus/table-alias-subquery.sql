-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/table-aliases.sql
SELECT src1.id FROM (SELECT * FROM src1 ORDER BY id LIMIT 1) a;
