-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/identifier-clause.sql

DELETE FROM IDENTIFIER('ta' || 'b') WHERE 1=0
