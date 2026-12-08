-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql
table windowTestData
|> select cate, sum(val) over w
   window w as (partition by cate order by val);
