-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-by-ordinal.sql
select a, b, count(1) from data group by 1, 2 with cube;
