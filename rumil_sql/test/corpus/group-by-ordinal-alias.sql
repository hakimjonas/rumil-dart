-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-by-ordinal.sql
select a as aa, b + 2 as bb, count(2) from data group by 1, 2;
