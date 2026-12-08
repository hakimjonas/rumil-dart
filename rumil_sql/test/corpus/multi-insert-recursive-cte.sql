-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte-recursion.sql

WITH RECURSIVE r(level) AS (
    VALUES (0)
    UNION ALL
    SELECT level + 1 FROM r WHERE level < 9
)
FROM r
INSERT INTO rt2 SELECT *
INSERT INTO rt2 SELECT *
