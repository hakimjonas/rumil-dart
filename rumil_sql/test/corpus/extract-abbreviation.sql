-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/extract.sql
select extract(y from c), extract(y from ntz), extract(y from i) from t;
