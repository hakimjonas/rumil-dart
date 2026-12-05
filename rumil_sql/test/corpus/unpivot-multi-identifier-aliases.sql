-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/identifier-clause.sql
SELECT * FROM unpivot_test UNPIVOT ((v1, v2) FOR col IN ((a, b) AS IDENTIFIER('cols_ab'), (b, c) AS IDENTIFIER('cols_bc'))) ORDER BY ALL;
