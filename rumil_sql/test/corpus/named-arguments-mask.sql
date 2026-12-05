-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/named-function-arguments.sql
SELECT mask('AbCD123-@$#', lowerChar => 'q', upperChar => 'Q', digitChar => 'd');
