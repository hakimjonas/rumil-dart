-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udaf/udaf.sql


CREATE FUNCTION myDoubleAvg AS 'test.org.apache.spark.sql.MyDoubleAvg'
