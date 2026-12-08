-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/extract.sql
select extract(year from c), extract(year from ntz), extract(year from i) from t;
