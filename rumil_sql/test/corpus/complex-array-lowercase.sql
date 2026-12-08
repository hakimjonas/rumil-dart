-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/generators.sql
SELECT explode(cast (null as array<int>))
