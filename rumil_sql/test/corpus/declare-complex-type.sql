-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-session-variables.sql

DECLARE OR REPLACE VARIABLE var1 MAP<string, double> DEFAULT MAP('Hello', 5.1, 'World', -7.1E10)
