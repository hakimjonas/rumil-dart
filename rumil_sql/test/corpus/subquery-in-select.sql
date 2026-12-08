-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/subquery/in-subquery/in-null-semantics.sql
select c, c in (select e from v_empty) from v;
