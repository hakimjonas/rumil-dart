-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/listagg.sql
SELECT listagg(col1) WITHIN GROUP (ORDER BY col1 DESC) OVER (PARTITION BY col2) FROM df;
