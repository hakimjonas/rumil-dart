-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- Selecting from a VALUES list.
from values (0), (1) tab(col)
|> select col as x
