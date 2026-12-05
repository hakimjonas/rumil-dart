-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-compatibility-functions.sql


-- type coercion
SELECT ifnull(1, 2.1d), ifnull(null, 2.1d)
