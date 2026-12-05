-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql
select int_price_variant:price::decimal(5, 2) from variant_test_data;
