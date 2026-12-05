-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-by-ordinal.sql
select a, count(a) from (select 1 as a) tmp group by 1 order by 1;
