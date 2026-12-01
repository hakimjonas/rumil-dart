-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/order-by-nulls-ordering.sql
select col1, col2, col3, sum(col2)
    over (partition by col1
       order by col3 desc nulls first, col2
       rows between 2 preceding and 2 following ) as sum_col2
from spark_10747 where col1 = 6 order by sum_col2;
