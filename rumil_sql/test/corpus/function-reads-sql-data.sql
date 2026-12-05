-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-udf.sql

CREATE FUNCTION foo3_12b(x INT) RETURNS INT READS SQL DATA RETURN x
