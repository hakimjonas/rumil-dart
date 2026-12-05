-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udtf/udtf.sql
SELECT * FROM UDTFCountSumLast(TABLE(t2) WITH SINGLE PARTITION)
