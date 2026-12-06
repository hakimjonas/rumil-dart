-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/describe-part-after-analyze.sql

ANALYZE TABLE t PARTITION (ds='2017-08-01', hr=10) COMPUTE STATISTICS
