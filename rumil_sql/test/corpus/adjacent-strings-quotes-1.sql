-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/literals.sql

SELECT "S" "par" "k" AS c1, 'S' 'par' 'k' AS c2, "S" 'par' "k" AS c3, 'S' "par" 'k' AS c4, "S"'par'"k" AS c5, 'S'"par"'k' AS c6
