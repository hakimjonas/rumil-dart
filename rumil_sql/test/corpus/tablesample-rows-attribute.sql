-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- The sampling method may not refer to attribute names from the input relation.
table t
|> tablesample (x rows)
