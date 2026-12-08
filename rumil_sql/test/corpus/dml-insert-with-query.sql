-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-command.sql



-- WITH inside INSERT
INSERT INTO cte_tbl WITH s AS (SELECT 44 AS col) SELECT * FROM s
