-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql
select array_variant:[0].id from variant_test_data;
