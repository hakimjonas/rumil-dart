-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/join.sql

create or replace temporary view b (x integer, y integer) using parquet
