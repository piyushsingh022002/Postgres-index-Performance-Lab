-- =====================================================================
-- 02_index_scan.sql — the same lookup through a B-tree index
-- ---------------------------------------------------------------------
-- Builds idx_users_email, shows its size and depth, and re-runs the
-- lookup. Compare "Buffers" and "Execution Time" with 01_seq_scan_cost.sql.
-- =====================================================================
\set ON_ERROR_STOP on
SET max_parallel_workers_per_gather = 0;
\timing on
CREATE INDEX IF NOT EXISTS idx_users_email ON users (email);
\timing off

\echo '--- Index size and B-tree depth ---'
-- bt_metap(...).level is the root's level; a tree of level 3 has 4 levels (root -> 2 internal -> leaf)
SELECT pg_size_pretty(pg_relation_size('idx_users_email')) AS index_size,
       (bt_metap('idx_users_email')).level + 1               AS btree_levels;

\echo '--- Lookup via the index ---'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM users WHERE email = 'user9999999@example.com';
