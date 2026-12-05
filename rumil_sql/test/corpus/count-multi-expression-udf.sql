-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udf/udf-count.sql


-- count with multiple expressions
SELECT udf(count(a, b)), udf(count(b, a)), udf(count(testData.*, testData.*)) FROM testData
