-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/timestamp.sql

-- truncation is OK for float/double
select TIMESTAMP_SECONDS(0.1234567d), TIMESTAMP_SECONDS(FLOAT(0.1234567))
