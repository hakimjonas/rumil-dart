-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql
select array_value_variant:item[0].model from variant_test_data;
