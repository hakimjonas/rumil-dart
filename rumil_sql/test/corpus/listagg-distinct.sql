-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/listagg.sql
SELECT listagg(DISTINCT col, ',') WITHIN GROUP (ORDER BY col) FROM VALUES (1), (2), (2), (3) AS t(col);
