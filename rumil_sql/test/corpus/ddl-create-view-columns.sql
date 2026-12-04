-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/change-column.sql


-- Change column can't apply to a temporary/global_temporary view
CREATE TEMPORARY VIEW temp_view(a, b) AS SELECT 1, "one"
