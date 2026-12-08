-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- Single PIPE token syntax (|): bitwise OR behavior.
----------------------------------------------------------------------------

-- This query is ambiguous because it can be parsed as either a sequence of pipe operators or
-- a bitwise OR operation like "select *, (x + 1 | extend) as y".
-- We test it as a valid query both ways.
-- This technically makes enabling the single-character pipe operator a breaking change;
-- however, an analysis of SQL usage found no instances of SELECT/EXTEND/etc. keywords
-- being used in bitwise OR operations.
from t
| extend 9 as `extend`
| select *, x + 1
| extend y
