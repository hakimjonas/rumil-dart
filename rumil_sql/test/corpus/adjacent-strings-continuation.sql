-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/strings.sql
--
-- Portions Copyright (c) 1996-2019, PostgreSQL Global Development Group
--
-- STRINGS
-- -- https://github.com/postgres/postgres/blob/REL_12_BETA2/src/test/regress/sql/strings.sql
-- Test various data entry syntaxes.
--

-- SQL string continuation syntax
-- E021-03 character string literals
SELECT 'first line'
' - next line'
	' - third line'
	AS `Three lines to one`
