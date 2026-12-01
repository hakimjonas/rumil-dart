-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/like-any.sql
SELECT company FROM like_any_table WHERE company LIKE ANY ('%oo%', '%in', 'fa%');
