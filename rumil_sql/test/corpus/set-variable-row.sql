-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-session-variables.sql

SET VARIABLE (var1, var2) = (SELECT c1, c2 FROM VALUES(10, 11) AS T(c1, c2))
