-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/group-analytics.sql
SELECT course, year, SUM(earnings) FROM courseSales GROUP BY course, year GROUPING SETS(course, year, ());
