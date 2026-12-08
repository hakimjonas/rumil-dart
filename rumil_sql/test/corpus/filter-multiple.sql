-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-by-filter.sql
SELECT COUNT(a) FILTER (WHERE a = 1), COUNT(b) FILTER (WHERE a > 1) FROM testData;
