-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/pipe-operators.sql


-- Complex chained query with single pipe.
from store_sales ss1
| where ss_store_sk = 4
| aggregate avg(ss_net_profit) rank_col
    group by ss_item_sk as item_sk
| select item_sk, rank_col
| where rank_col > 0
| order by rank_col desc
| limit 1000
