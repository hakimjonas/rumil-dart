-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/time.sql
SELECT TIME'12:30' - INTERVAL '12:29:59.000001' HOUR TO SECOND;
