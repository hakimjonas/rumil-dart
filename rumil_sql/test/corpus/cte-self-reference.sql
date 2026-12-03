-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cte.sql
WITH s AS (SELECT 1 FROM s) SELECT * FROM s
