-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/array.sql
select array_append(CAST(null AS ARRAY<String>), 'a')
