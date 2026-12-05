-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/show-tables.sql

SHOW TABLE EXTENDED LIKE 'show_t*' PARTITION(c='Us', d=1)
