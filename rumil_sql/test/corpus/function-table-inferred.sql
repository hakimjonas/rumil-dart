-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-udf.sql


-- 1.11.b Table UDF without TABLE schema - schema inferred from body
-- Simple SELECT with literals
CREATE OR REPLACE FUNCTION foo1_11l() RETURNS TABLE RETURN SELECT 1 as id, 'hello' as name
