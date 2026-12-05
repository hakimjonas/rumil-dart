-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/join-nearest-by.sql
SELECT a.user_id AS a_id, b.user_id AS b_id
FROM users a JOIN users b
  APPROX NEAREST 1 BY DISTANCE abs(a.score - b.score)
ORDER BY a.user_id, b.user_id
