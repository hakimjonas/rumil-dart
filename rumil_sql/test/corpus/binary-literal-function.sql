-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/kllquantiles.sql
SELECT kll_sketch_get_n_bigint(X'deadbeef') AS invalid_binary_bigint;
