-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/typeCoercion/native/stringCastAndExpressions.sql
select cast(a as map<string, string>) from t
