-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/variant/named-function-arguments.sql
SELECT * FROM variant_explode(input => parse_json('["hello", "world"]'));
