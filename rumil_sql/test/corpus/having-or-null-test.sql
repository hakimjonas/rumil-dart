-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/having.sql
SELECT 1 GROUP BY COALESCE(1, 1) HAVING COALESCE(1, 1) = 1 OR COALESCE(1, 1) IS NOT NULL;
