-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-udf.sql


-- 3.12 SQL data access routine
-- Scalar functions
CREATE FUNCTION foo3_12a(x INT) RETURNS INT CONTAINS SQL RETURN x
