-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/typeCoercion/native/stringCastAndExpressions.sql
-- casting to array, struct or map throws exception
select cast(a as array<string>) from t
