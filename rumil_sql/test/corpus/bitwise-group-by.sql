-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/bitwise.sql
SELECT bit_xor(b3) FROM bitwise_test GROUP BY b1 & 1;
