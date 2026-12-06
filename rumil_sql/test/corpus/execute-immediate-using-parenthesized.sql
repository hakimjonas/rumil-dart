-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/execute-immediate.sql

EXECUTE IMMEDIATE 'SELECT * from tbl_view where name = ? or name = ?' USING (a, 'name2');
