-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/identifier-clause.sql

REPLACE TABLE IDENTIFIER('identifier_clauses.' || 'tab')(c1 INT) USING CSV;
