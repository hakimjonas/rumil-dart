-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/describe-part-after-analyze.sql



INSERT INTO TABLE t PARTITION (ds='2017-08-01', hr=10)
VALUES ('k1', 100), ('k2', 200), ('k3', 300)
