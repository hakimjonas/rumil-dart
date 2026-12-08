-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


table t
|> tablesample (bucket 1 out of 1) repeatable (0)
