-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/struct.sql
SELECT ID, STRUCT(ST.*,CAST(ID AS STRING) AS E) NST FROM tbl_x
