-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/struct.sql
SELECT ID, STRUCT(ST.C as STC, ST.D as STD).STD FROM tbl_x
