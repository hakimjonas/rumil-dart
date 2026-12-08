-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/scalar-subquery/scalar-subquery-group-by.sql
select * from x where (select count(*) from y where y1 = x1 group by y1) = 1;
