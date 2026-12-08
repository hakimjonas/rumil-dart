-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/generators-resolution-edge-cases.sql
SELECT explode(array(1, 2)) AS a, posexplode(array('x', 'y', 'z')) AS (pos, b)
