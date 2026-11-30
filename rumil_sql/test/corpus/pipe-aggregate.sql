-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql
table t |> aggregate sum(x) as s group by y;
