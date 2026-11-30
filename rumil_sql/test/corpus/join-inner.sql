-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/inner-join.sql
SELECT tb.* FROM ta INNER JOIN tb ON ta.a = tb.a AND ta.tag = tb.tag;
