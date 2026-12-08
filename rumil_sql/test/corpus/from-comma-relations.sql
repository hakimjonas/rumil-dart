-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- Selecting from multiple relations.
from t, other
|> select t.x + other.a as z
