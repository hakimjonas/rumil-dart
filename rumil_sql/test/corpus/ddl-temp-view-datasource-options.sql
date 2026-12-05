-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/describe.sql

CREATE TEMPORARY VIEW temp_Data_Source_View
  USING org.apache.spark.sql.sources.DDLScanSource
  OPTIONS (
    From '1',
    To '10',
    Table 'test1')
