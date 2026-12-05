-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/operators.sql
select -(key + 1), - key + 1, +(key + 5) from testdata where key = 1;
