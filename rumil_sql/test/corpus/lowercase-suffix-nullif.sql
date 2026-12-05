-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-compatibility-functions.sql

SELECT nullif(1, 2.1d), nullif(1, 1.0d)
