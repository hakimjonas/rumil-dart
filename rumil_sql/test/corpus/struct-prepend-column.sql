-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/struct.sql
SELECT ID, STRUCT(CAST(ID AS STRING) AS AA, ST.*) NST FROM tbl_x
