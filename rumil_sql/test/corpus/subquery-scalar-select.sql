-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/scalar-subquery/scalar-subquery-count-bug.sql
select *, (select count(*) from r where l.a = r.c) from l;
