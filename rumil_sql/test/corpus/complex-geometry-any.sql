-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/st-functions.sql
-- Error handling: mismatched SRIDs.
SELECT CAST(ST_GeogFromWKB(X'0101000000000000000000f03f0000000000000040') AS GEOMETRY(ANY)) AS result
