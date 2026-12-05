-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/st-functions.sql
-- Casting GEOGRAPHY(<srid>) to GEOGRAPHY(ANY) is allowed.
SELECT hex(ST_AsBinary(CAST(ST_GeogFromWKB(X'0101000000000000000000f03f0000000000000040') AS GEOGRAPHY(ANY)))) AS result
