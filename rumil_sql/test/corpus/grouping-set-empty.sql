-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/grouping_set.sql
SELECT a, b, c, count(d) FROM grouping GROUP BY a, b, c GROUPING SETS (());
