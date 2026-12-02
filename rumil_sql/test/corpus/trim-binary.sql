-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/strings.sql
SELECT trim(binary('\\000') from binary('\\000Tom\\000'))
