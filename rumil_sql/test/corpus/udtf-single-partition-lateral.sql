-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udtf/udtf.sql
SELECT * FROM
    VALUES (0), (1) AS t(col)
    JOIN LATERAL
    UDTFWithSinglePartition(0, TABLE(t2) PARTITION BY partition_col)
