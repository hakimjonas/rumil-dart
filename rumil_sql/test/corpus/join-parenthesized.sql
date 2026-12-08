-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/cross-join.sql
select * from ((A join B on (a = b)) cross join C) join D on (a = d);
