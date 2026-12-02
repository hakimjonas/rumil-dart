-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/misc-functions.sql
select typeof(date '1986-05-23'),  typeof(timestamp '1986-05-23'), typeof(interval '23 days')
