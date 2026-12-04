-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-by-all.sql


-- a column named "all" would still work
select all, city, count(*) from (select country as all, city, id from data) group by all, city
