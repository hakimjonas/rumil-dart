-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/group-by-ordinal.sql
select a, sum(b) from data group by 1;
