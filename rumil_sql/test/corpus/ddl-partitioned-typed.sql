-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/explain.sql

CREATE table  explain_temp5 (key int) USING PARQUET PARTITIONED BY(val string)
