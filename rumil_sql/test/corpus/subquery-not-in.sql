-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/in-subquery/in-nullability.sql
select * from t0 where a_nonnullable not in (select b_nullable from t1);
