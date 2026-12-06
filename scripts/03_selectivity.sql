-- =====================================================================
-- 03_selectivity.sql — when PostgreSQL ignores your index (on purpose)
-- ---------------------------------------------------------------------
-- Every row has age >= 20, so the query returns the whole table.
-- The planner chooses a sequential scan even though idx_users_age exists,
-- because reading pages in order is cheaper than millions of random
-- index-driven heap fetches.
-- =====================================================================
\set ON_ERROR_STOP on
SET max_parallel_workers_per_gather = 0;
CREATE INDEX IF NOT EXISTS idx_users_age ON users (age);
ANALYZE users;

\echo '--- Low selectivity (returns ~100% of rows): expect Seq Scan ---'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM users WHERE age >= 20;

\echo '--- High selectivity (returns ~2.5% of rows): expect Bitmap/Index Scan ---'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM users WHERE age = 42;

\echo '--- Forcing the index for the 100% case, to see why the planner avoided it ---'
SET enable_seqscan = off;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM users WHERE age >= 20;
RESET enable_seqscan;

DROP INDEX idx_users_age;
