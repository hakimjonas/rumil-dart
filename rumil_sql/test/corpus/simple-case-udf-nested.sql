-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udf/postgreSQL/udf-case.sql
SELECT CASE
  (CASE vol('bar')
    WHEN udf('foo') THEN 'it was foo!'
    WHEN udf(vol(null)) THEN 'null input'
    WHEN 'bar' THEN 'it was bar!' END
  )
  WHEN udf('it was foo!') THEN 'foo recognized'
  WHEN 'it was bar!' THEN udf('bar recognized')
  ELSE 'unrecognized' END AS col
