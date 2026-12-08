-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/st-functions.sql
-- Casting GEOMETRY(ANY) to GEOMETRY(<srid>) is not allowed.
SELECT CAST(ST_GeomFromWKB(X'0101000000000000000000f03f0000000000000040')::GEOMETRY(ANY) AS GEOMETRY(4326)) AS result
