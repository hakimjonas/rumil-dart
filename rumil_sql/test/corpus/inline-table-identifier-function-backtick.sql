-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/identifier-clause.sql

SELECT `IDENTIFIER`('abs')(c1) FROM VALUES(-1) AS T(c1)
