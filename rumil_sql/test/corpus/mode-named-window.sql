-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/mode.sql
SELECT
    employee_name,
    department,
    salary,
    mode() WITHIN GROUP (ORDER BY salary) OVER w
FROM basic_pays
WHERE salary > 8900
WINDOW w AS (PARTITION BY department)
ORDER BY salary;
