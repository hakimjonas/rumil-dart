-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/charvarchar.sql


create table char_tbl2 using parquet as select * from char_tbl
