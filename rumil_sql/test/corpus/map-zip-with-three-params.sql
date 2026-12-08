-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/typeCoercion/native/mapZipWith.sql
SELECT map_zip_with(tinyint_map, smallint_map, (k, v1, v2) -> struct(k, v1, v2)) m;
