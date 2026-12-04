-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/identifier-clause.sql

CREATE VIEW IDENTIFIER('a.b.c')(c1) AS VALUES(1)
