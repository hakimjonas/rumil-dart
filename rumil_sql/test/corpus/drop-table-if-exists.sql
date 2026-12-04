-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/collations-basic.sql
-- test cases for collation support

-- Clean up any leftover tables from previous runs (e.g. shared warehouse across config dimensions)
drop table if exists t2
