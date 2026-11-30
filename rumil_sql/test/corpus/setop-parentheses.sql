-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/union.sql
(SELECT 1 UNION SELECT 2) INTERSECT SELECT 3;
