-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- Sort and distribute by.
table t
|> sort by x distribute by x
