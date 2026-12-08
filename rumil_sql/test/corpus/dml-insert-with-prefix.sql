-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-command.sql



-- INSERT inside WITH
WITH s AS (SELECT 43 AS col)
INSERT INTO cte_tbl SELECT * FROM S
