-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/show-tblproperties.sql


-- create a view with properties
CREATE VIEW view TBLPROPERTIES('p1'='v1', 'p2'='v2') AS SELECT 1 AS c1
