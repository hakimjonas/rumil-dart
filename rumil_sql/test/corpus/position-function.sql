-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/string-functions.sql
select position('bar' in 'foobarbar'), position(null, 'foobarbar'), position('aaads', null)
