-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/join-empty-relation.sql
SELECT * FROM t1 RIGHT OUTER JOIN empty_table;
