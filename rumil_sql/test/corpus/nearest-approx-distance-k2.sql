-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/join-nearest-by.sql
SELECT u.user_id, p.product, p.pscore
FROM users u JOIN products p
  APPROX NEAREST 2 BY DISTANCE abs(u.score - p.pscore)
