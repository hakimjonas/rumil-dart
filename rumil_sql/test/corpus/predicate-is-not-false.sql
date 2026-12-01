-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/boolean.sql
SELECT '' AS `Not False`, f1
   FROM BOOLTBL1
   WHERE f1 IS NOT FALSE;
