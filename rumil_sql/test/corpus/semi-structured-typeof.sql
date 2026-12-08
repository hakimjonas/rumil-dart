-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql
select typeof(multi_field_variant:name) from variant_test_data;
