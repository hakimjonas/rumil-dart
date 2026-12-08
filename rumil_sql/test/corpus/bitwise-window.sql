-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/bitwise.sql
SELECT b1, b2, bit_xor(b2) OVER (PARTITION BY b1 ORDER BY b2) FROM bitwise_test;
