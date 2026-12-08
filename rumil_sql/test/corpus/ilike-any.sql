-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/ilike-any.sql
SELECT company FROM ilike_any_table WHERE company ILIKE ANY ('%oo%', '%IN', 'fA%');
