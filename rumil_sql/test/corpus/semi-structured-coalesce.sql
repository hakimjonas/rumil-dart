-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql
select coalesce(multi_field_variant:missing_field, 'default_value') from variant_test_data;
