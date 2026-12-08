-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/case.sql
SELECT CASE 1 WHEN 0 THEN 1/0 WHEN 1 THEN 1 ELSE 2/0 END
