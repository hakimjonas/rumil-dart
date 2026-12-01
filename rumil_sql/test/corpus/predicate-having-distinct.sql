-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/groupingsets.sql
select a,count(*) from gstest2 group by rollup(a) having a is distinct from 1 order by a
