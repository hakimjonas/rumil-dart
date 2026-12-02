-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/struct.sql
SELECT STRUCT(col1 AS a) AS b, b AS c FROM VALUES(1) GROUP BY b
