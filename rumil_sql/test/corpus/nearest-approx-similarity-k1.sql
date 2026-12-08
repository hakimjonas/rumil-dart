-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/join-nearest-by.sql
SELECT u.user_id, p.product
FROM users u JOIN products p
  APPROX NEAREST 1 BY SIMILARITY -abs(u.score - p.pscore)
