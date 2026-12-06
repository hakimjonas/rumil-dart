-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-command.sql

WITH s AS (SELECT 45 AS col)
FROM s
INSERT INTO cte_tbl SELECT col
INSERT INTO cte_tbl2 SELECT col
