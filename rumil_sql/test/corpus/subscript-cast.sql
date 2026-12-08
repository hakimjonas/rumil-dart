-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cast.sql
SELECT map(1, '123', 2, '456')[1] :: int;
