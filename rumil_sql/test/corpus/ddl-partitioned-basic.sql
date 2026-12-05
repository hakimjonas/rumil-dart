-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/show-tables.sql

CREATE TABLE show_t1(a String, b Int, c String, d String) USING parquet PARTITIONED BY (c, d)
