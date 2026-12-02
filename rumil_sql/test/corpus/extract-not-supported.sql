-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/extract.sql
select extract(not_supported from c) from t;
