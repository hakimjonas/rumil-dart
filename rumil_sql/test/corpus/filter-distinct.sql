-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/group-by-filter.sql
SELECT COUNT(DISTINCT id) FILTER (WHERE date_format(hiredate, "yyyy-MM-dd HH:mm:ss") = "2001-01-01 00:00:00") FROM emp;
