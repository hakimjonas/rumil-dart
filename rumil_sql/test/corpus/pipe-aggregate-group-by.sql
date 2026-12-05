-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- The AGGREGATE GROUP BY list cannot be empty.
table other
|> aggregate group by
