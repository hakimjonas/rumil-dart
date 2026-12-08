-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/identifier-clause.sql

cache table identifier('t1') as (select my_col from (values (1), (2), (1) as (my_col)) group by 1)
