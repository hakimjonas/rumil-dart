-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/join-empty-relation.sql
SELECT * FROM t1 LEFT ANTI JOIN empty_table;
