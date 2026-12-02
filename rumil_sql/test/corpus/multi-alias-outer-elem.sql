-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/generators.sql
SELECT posexplode_outer(array(a, b)) AS (elem, elem2) FROM testData
