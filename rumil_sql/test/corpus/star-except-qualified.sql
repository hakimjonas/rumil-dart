-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/selectExcept.sql
SELECT tbl_view.* EXCEPT (name) FROM tbl_view;
