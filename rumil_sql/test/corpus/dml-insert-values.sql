-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/insert.sql


-- [SPARK-29119] DEFAULT option is not supported in Spark
-- [SPARK-20845] Support specification of column names in INSERT INTO
-- Skip a test below because the PK constraint is violated and the query fails in PostgreSQL
-- insert into inserttest (col1, col2, col3) values (DEFAULT, DEFAULT, DEFAULT);
-- insert into inserttest (col2, col3) values (3, DEFAULT);
insert into inserttest  values (NULL, 3, 'testing')
