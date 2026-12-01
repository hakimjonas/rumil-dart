-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/bitwise.sql
SELECT b1, bit_xor(b2) FROM bitwise_test GROUP BY b1 HAVING bit_and(b2) < 7;
