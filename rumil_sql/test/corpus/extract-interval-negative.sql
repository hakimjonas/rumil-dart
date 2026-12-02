-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/extract.sql
select extract(YEAR from -interval '2-1' YEAR TO MONTH);
