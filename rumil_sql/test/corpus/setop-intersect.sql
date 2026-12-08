-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/intersect-all.sql
SELECT * FROM tab1 INTERSECT ALL SELECT * FROM tab2;
