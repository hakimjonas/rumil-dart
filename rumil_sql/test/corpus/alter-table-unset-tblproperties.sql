-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/describe-table-after-alter-table.sql



-- ALTER UNSET PROPERTIES COMMENT
ALTER TABLE table_comment UNSET TBLPROPERTIES IF EXISTS ('comment')
