-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/identifier-clause.sql

CREATE TABLE IDENTIFIER('ta' || 'b')(c1 INT) USING CSV
