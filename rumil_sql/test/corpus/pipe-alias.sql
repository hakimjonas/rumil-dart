-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql
values (1), (2) as t(x) |> as u |> select x;
