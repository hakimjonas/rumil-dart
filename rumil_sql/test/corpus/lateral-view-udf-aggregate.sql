-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/udf/postgreSQL/udf-aggregates_part2.sql

-- explain
--  select max(unique2), generate_series(1,3) as g from tenk1 order by g desc;
select t1.max_unique2, udf(g) from (select max(udf(unique2)) as max_unique2 FROM tenk1) t1 LATERAL VIEW explode(array(1,2,3)) t2 AS g order by g desc
