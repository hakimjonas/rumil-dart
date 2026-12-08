-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/qualify.sql


SELECT city, car_model
FROM dealer
QUALIFY RANK() OVER (PARTITION BY car_model ORDER BY quantity) = 1
ORDER BY car_model, city
