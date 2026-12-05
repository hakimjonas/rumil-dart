-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/subquery-nested-data.sql
select * from x where (select sum(y2) from y where xm[1] = ym[1]) > 2;
