-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/typeCoercion/native/windowFrameCoercion.sql
SELECT COUNT(*) OVER (PARTITION BY 1 ORDER BY cast(1 as int) DESC RANGE BETWEEN CURRENT ROW AND 1 FOLLOWING) FROM t;
