-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/describe.sql


CREATE TABLE f USING json PARTITIONED BY (B, C) AS SELECT 'APACHE' A, CAST('SPARK' AS BINARY) B, TIMESTAMP'2018-11-17 13:33:33' C
