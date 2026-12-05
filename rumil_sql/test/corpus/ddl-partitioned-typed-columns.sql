-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/charvarchar.sql


create table char_part(c1 char(5), c2 char(2), v1 varchar(6), v2 varchar(2)) using parquet partitioned by (v2, c2)
