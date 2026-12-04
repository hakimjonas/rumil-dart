-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- Selecting from lateral view.
from t lateral view explode(array(100, 101)) as ly
|> select t.x + ly as z
