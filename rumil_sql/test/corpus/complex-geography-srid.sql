-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/st-functions.sql
-- Casting GEOGRAPHY(ANY) to GEOGRAPHY(<srid>) is not allowed.
SELECT CAST(ST_GeogFromWKB(X'0101000000000000000000f03f0000000000000040')::GEOGRAPHY(ANY) AS GEOGRAPHY(4326)) AS result
