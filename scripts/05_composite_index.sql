-- =====================================================================
-- 05_composite_index.sql — column order in multicolumn indexes
-- ---------------------------------------------------------------------
-- Query: one user's pending orders, newest first, on 5,000,000 orders.
-- Compares: no index  vs  wrong column order  vs  right column order,
-- then shows a query the "right" index cannot help.
-- =====================================================================
\set ON_ERROR_STOP on
SET max_parallel_workers_per_gather = 0;

DROP TABLE IF EXISTS orders;
CREATE TABLE orders (
    id          BIGSERIAL PRIMARY KEY,
    user_id     INT,
    status      TEXT,
    amount      NUMERIC(10,2),
    created_at  TIMESTAMP
);

INSERT INTO orders (user_id, status, amount, created_at)
SELECT (random() * 100000)::int,
       (ARRAY['pending','paid','shipped','delivered'])[1 + (i % 4)],
       (random() * 500)::numeric(10,2),
       now() - make_interval(secs => random() * 31536000)
FROM generate_series(1, 5000000) AS i;
VACUUM ANALYZE orders;

\echo '=== 1. No index ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE user_id = 42 AND status = 'pending' ORDER BY created_at DESC;

\echo '=== 2. Wrong order: (status, created_at, user_id) ==='
CREATE INDEX idx_orders_wrong ON orders (status, created_at DESC, user_id);
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE user_id = 42 AND status = 'pending' ORDER BY created_at DESC;
DROP INDEX idx_orders_wrong;

\echo '=== 3. Right order: (user_id, status, created_at DESC) ==='
-- Equality columns first (most selective first), then the ORDER BY column.
CREATE INDEX idx_orders_user_status_created ON orders (user_id, status, created_at DESC);
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE user_id = 42 AND status = 'pending' ORDER BY created_at DESC;

\echo '=== 4. Same index, query without the leading column -> cannot use it ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE status = 'pending' AND created_at > now() - INTERVAL '1 hour';
