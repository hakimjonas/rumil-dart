-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/like-all.sql
SELECT company FROM like_all_table WHERE company LIKE ALL ('%oo%', '%go%');
