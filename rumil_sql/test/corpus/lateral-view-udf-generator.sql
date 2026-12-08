-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/sql-udf.sql


-- in generate: unsupported
SELECT * FROM ta LATERAL VIEW EXPLODE(ARRAY(foo3_1b(x[0]), foo3_1b(x[1]))) AS t
