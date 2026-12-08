-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- Selecting from multiple relations with join.
from t join other on (t.x = other.a)
|> select t.x + other.a as z
