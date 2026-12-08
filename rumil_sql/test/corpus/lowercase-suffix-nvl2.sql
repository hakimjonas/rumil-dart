-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-compatibility-functions.sql

SELECT nvl2(null, 1, 2.1d), nvl2('n', 1, 2.1d)
