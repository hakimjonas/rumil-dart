-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- Selecting struct fields using a table alias.
from st as st_alias
|> select st_alias.col.i1
