-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/unpivot.sql
SELECT * FROM courseEarnings
UNPIVOT INCLUDE NULLS (
  earningsYear FOR year IN (`2012`, `2013`, `2014`)
);
