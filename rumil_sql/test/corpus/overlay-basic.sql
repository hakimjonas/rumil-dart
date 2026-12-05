-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/strings.sql
SELECT OVERLAY('abcdef' PLACING '45' FROM 4) AS `abc45f`
