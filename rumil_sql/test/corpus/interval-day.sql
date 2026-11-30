-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/interval.sql
select interval '3' day + interval '2-2' year to month;
