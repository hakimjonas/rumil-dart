-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/unpivot.sql
SELECT * FROM courseEarnings
UNPIVOT (
  earningsYear FOR year IN (`2012` as `twenty-twelve`, `2013` as `twenty-thirteen`, `2014` as `twenty-fourteen`)
);
