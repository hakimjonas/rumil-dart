-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-recursion.sql
WITH RECURSIVE t MAX RECURSION LEVEL 100 AS (
    SELECT 1 AS n
    UNION ALL
    SELECT n + 1 FROM t WHERE n < 60
    )
SELECT * FROM t LIMIT ALL
