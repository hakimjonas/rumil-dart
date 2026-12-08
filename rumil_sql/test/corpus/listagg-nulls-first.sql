-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/listagg.sql
SELECT listagg(DISTINCT col, ',') WITHIN GROUP (ORDER BY col NULLS FIRST) FROM VALUES (1), (null), (2), (null) AS t(col);
