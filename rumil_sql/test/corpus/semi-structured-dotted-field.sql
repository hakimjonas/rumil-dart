-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql
select special_chars_variant:['field.name']::string from variant_test_data;
