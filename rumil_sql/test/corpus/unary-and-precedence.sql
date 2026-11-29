-- Source: apache/spark sql/core/src/test/resources/sql-tests/inputs/operators.sql
select -(key + 1), - key + 1, +(key + 5) from testdata where key = 1;
