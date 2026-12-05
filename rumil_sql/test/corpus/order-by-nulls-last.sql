-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/order-by-nulls-ordering.sql
SELECT COL1, COL2, COL3 FROM spark_10747 ORDER BY COL3 NULLS LAST, COL2;
