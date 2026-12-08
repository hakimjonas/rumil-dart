-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/describe-part-after-analyze.sql

ANALYZE TABLE t PARTITION (ds, hr) COMPUTE STATISTICS
