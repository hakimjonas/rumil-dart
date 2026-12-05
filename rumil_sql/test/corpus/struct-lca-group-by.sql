-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/struct.sql
SELECT STRUCT(1 AS a) AS b, b AS c GROUP BY b
