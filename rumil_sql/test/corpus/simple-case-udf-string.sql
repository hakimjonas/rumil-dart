-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udf/postgreSQL/udf-case.sql
SELECT CASE 'a' WHEN 'a' THEN udf(1) ELSE udf(2) END
