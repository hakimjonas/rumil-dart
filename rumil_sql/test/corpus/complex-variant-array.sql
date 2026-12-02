-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant-field-extractions.sql
select count(*) from (select explode(cast(multi_field_variant:scores as array<int>)) as score from variant_test_data)
