-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-udf.sql
-- test cases for SQL User Defined Functions

-- 1. CREATE FUNCTION
-- 1.1 Parameter
-- 1.1.a A scalar function with various numbers of parameter
-- Expect success
CREATE FUNCTION foo1a0() RETURNS INT RETURN 1
