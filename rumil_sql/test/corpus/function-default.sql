-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-udf.sql


-- 1.1.d DEFAULT parameters
-- A NULL default
CREATE OR REPLACE FUNCTION foo1d1(a INT DEFAULT NULL) RETURNS INT RETURN a
