-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/string-functions.sql
SELECT trim(BOTH 'x' FROM 'xxxbarxxx'), trim('x' FROM 'xxxbarxxx')
