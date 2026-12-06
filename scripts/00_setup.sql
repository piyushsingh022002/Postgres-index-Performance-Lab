-- =====================================================================
-- 00_setup.sql — build the 10-million-row test table
-- ---------------------------------------------------------------------
-- Creates `users` (10M rows, ~880 MB) and prints its physical size.
-- Runtime: ~30–90 s depending on hardware.
-- Override the row count:  psql -v rows=1000000 -f 00_setup.sql
-- =====================================================================
\set ON_ERROR_STOP on
\if :{?rows}
\else
  \set rows 10000000
\endif
\timing on

CREATE EXTENSION IF NOT EXISTS pageinspect;   -- used to inspect B-tree depth

DROP TABLE IF EXISTS users CASCADE;

CREATE TABLE users (
    id          BIGSERIAL PRIMARY KEY,
    name        TEXT,
    email       TEXT,
    age         INT,
    created_at  TIMESTAMP
);

INSERT INTO users (name, email, age, created_at)
SELECT 'User ' || i,
       'user' || i || '@example.com',
       20 + (i % 40),                               -- every age is >= 20
       now() - make_interval(secs => i)
FROM generate_series(1, :rows) AS i;

-- Refresh planner statistics and the visibility map
VACUUM ANALYZE users;

\echo '--- Physical size of the table ---'
SELECT count(*)                                          AS rows,
       pg_size_pretty(pg_relation_size('users'))         AS heap_size,
       pg_relation_size('users') / current_setting('block_size')::int AS pages,
       current_setting('block_size')                     AS page_size_bytes
FROM users;
