-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/ilike-all.sql
SELECT company FROM ilike_all_table WHERE company ILIKE ALL ('%oO%', '%Go%');
