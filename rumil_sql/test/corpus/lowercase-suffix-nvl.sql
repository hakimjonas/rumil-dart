-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-compatibility-functions.sql

SELECT nvl(1, 2.1d), nvl(null, 2.1d)
