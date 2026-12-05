-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql
table t |> select x, y | where x < 2 |> extend x + 1 as z | order by z;
