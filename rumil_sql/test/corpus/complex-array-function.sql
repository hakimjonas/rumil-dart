-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/higher-order-functions.sql
-- Transform a null array
select transform(cast(null as array<int>), x -> x + 1) as v
