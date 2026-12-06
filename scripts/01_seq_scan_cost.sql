-- =====================================================================
-- 01_seq_scan_cost.sql — what a sequential scan costs, and why
-- ---------------------------------------------------------------------
-- 1. Recomputes the planner's cost estimate by hand from pg_class and
--    the cost constants, then compares it with EXPLAIN.
-- 2. Runs the real query with EXPLAIN (ANALYZE, BUFFERS) to show pages
--    read, rows discarded and I/O time.
-- =====================================================================
\set ON_ERROR_STOP on
DROP INDEX IF EXISTS idx_users_email;          -- make sure no index helps
SET max_parallel_workers_per_gather = 0;       -- one process: easier to reason about
SET track_io_timing = on;                      -- needs superuser or pg_read_all_settings-level rights

\echo '--- Planner cost model, computed by hand ---'
-- Seq Scan cost = seq_page_cost   * pages
--               + cpu_tuple_cost  * rows      (process each tuple)
--               + cpu_operator_cost * rows    (evaluate the WHERE clause once per tuple)
SELECT c.relpages                                              AS pages,
       c.reltuples::bigint                                     AS est_rows,
       current_setting('seq_page_cost')::float8 * c.relpages   AS io_cost,
       current_setting('cpu_tuple_cost')::float8 * c.reltuples AS tuple_cost,
       current_setting('cpu_operator_cost')::float8 * c.reltuples AS filter_cost,
       round(( current_setting('seq_page_cost')::float8     * c.relpages
             + current_setting('cpu_tuple_cost')::float8    * c.reltuples
             + current_setting('cpu_operator_cost')::float8 * c.reltuples)::numeric, 2) AS total_estimated_cost
FROM pg_class c
WHERE c.relname = 'users';

\echo '--- The planner''s own estimate (should match the total above) ---'
EXPLAIN
SELECT * FROM users WHERE email = 'user9999999@example.com';

\echo '--- Actual execution ---'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM users WHERE email = 'user9999999@example.com';

\echo '--- Same query with parallel workers (default behaviour) ---'
RESET max_parallel_workers_per_gather;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM users WHERE email = 'user9999999@example.com';
