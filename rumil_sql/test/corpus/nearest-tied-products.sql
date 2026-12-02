-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/join-nearest-by.sql
SELECT u.user_id, COUNT(*) AS num_matches
FROM users u JOIN tied_products p
  APPROX NEAREST 2 BY DISTANCE abs(u.score - p.pscore)
GROUP BY u.user_id
ORDER BY u.user_id
