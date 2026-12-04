-- Source: apache/spark v4.2.1 sql/core/src/test/resources/sql-tests/inputs/postgreSQL/create_view.sql

-- Skip the test below because of PostgreSQL specific cases
-- select pg_get_ruledef(oid, true) from pg_rewrite
--   where ev_class = 'tt23v'::regclass and ev_type = '1';

-- clean up all the random objects we made above
DROP SCHEMA temp_view_test CASCADE
