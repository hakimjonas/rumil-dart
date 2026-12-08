-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql
select nested_variant:metadata.tags[0] from variant_test_data;
