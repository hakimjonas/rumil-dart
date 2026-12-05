-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/timestamp.sql

select TIMESTAMP_SECONDS(1.23), TIMESTAMP_SECONDS(1.23d), TIMESTAMP_SECONDS(FLOAT(1.23))
