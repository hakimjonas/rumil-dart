-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/qualify.sql


SELECT city, car_model, RANK() OVER (PARTITION BY car_model ORDER BY quantity) AS rank
FROM dealer
QUALIFY rank = 1
ORDER BY car_model, city
