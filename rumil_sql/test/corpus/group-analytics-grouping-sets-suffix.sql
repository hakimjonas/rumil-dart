-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-analytics.sql
SELECT course, year, SUM(earnings) FROM courseSales GROUP BY course, year GROUPING SETS(course, year, ());
