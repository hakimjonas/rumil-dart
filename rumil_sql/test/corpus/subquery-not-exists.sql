-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/exists-subquery/exists-count-bug.sql
select * from t1 where not exists (select count(*) from t2 where t2.c1 = t1.c1);
