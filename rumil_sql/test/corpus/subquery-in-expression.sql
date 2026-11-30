-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/in-subquery/in-count-bug.sql
select * from t1 where c1 in (select count(*) + 1 from t2 where t2.c1 = t1.c1);
