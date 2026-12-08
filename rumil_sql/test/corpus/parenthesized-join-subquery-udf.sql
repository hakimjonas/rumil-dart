-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udf/postgreSQL/udf-join.sql

-- select * from (select f1 as x from int4_tbl) ss1 join int4_tbl i4 on x = f1,
--   lateral (values(x)) ss2(y);
select * from ((select f1/2 as x from int4_tbl) ss1 join int4_tbl i4 on x = f1) j,
  lateral (select x) ss2(y)
