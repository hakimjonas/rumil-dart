-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql
table t |> inner join values (1), (2) rhs(a) using (a);
