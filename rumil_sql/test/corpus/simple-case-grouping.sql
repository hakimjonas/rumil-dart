-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/groupingsets.sql
select v||'a', case grouping(v||'a') when 1 then 1 else 0 end, count(*)
  -- from unnest(array[1,1], array['a','b']) u(i,v)
  from values (1, 'a'), (1, 'b') u(i,v)
 group by rollup(i, v||'a') order by 1,3
