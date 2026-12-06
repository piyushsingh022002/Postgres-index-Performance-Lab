# ✅ Practical indexing checklist

## Before you create an index

- [ ] **Start from a real query**, not a column. Which query is slow, how often does it run, and how fast must it be?
- [ ] **Run `EXPLAIN (ANALYZE, BUFFERS)`** and confirm the problem: high `Rows Removed by Filter`, many `shared read` pages, a big `Sort`.
- [ ] **Check selectivity.** Will the index return a *small* fraction of rows? If the query needs most of the table, an index won't help.
- [ ] **Check existing indexes.** An index on `(a, b)` already serves queries on `a`, so don't add a separate `(a)`.
- [ ] **Consider the write path.** Is this table insert- or update-heavy? Every index slows every write.

## Designing the index

- [ ] **Composite order:** equality columns first, then range columns, then `ORDER BY` columns.
- [ ] **Match sort direction** for `ORDER BY ... DESC` on multi-column sorts: `(user_id, created_at DESC)`.
- [ ] **Partial index** when queries always target a subset:
      `CREATE INDEX ON orders (user_id) WHERE status = 'pending';`
- [ ] **Covering index** (`INCLUDE`) to enable Index Only Scans:
      `CREATE INDEX ON orders (user_id) INCLUDE (amount);`
- [ ] **Expression index** when you filter on an expression:
      `CREATE INDEX ON users (lower(email));` → `WHERE lower(email) = ...`
- [ ] **Right index type:** B-tree (default; `=`, ranges, sorting) · GIN (JSONB, arrays, full-text) · GiST (geometry, ranges) · BRIN (huge, naturally ordered tables such as time-series).

## Creating it safely in production

- [ ] Use **`CREATE INDEX CONCURRENTLY`** to avoid blocking writes (it can't run inside a transaction block).
- [ ] If a concurrent build fails, it leaves an **INVALID** index: drop it and retry.
- [ ] Ship it through a **migration tool** (Flyway, Liquibase, etc.) like any other schema change.
- [ ] **`ANALYZE`** the table afterwards and re-check the plan.

## After it's live

- [ ] Re-run `EXPLAIN (ANALYZE, BUFFERS)` and confirm the plan uses it and that **buffers dropped**.
- [ ] Watch write latency and table + index size.
- [ ] Periodically review **unused indexes** (`pg_stat_user_indexes.idx_scan = 0`), checking replicas too, before dropping.
- [ ] Watch **bloat** on heavily updated tables; make sure autovacuum keeps up.

## Anti-patterns 🚫

- Indexing **every column** "just in case".
- Indexing low-cardinality columns alone (`status`, `is_active`) when they match most rows; use a **partial** index instead.
- Wrapping indexed columns in functions in `WHERE` (`WHERE date(created_at) = ...`) without an expression index.
- Leading-wildcard `LIKE '%term'` on a B-tree; consider `pg_trgm` + GIN.
- Trusting `EXPLAIN` without `ANALYZE` when estimates might be wrong.

📚 [Index Types](https://www.postgresql.org/docs/16/indexes-types.html) · [Partial Indexes](https://www.postgresql.org/docs/16/indexes-partial.html) · [Indexes on Expressions](https://www.postgresql.org/docs/16/indexes-expressional.html) · [Index-Only Scans and Covering Indexes](https://www.postgresql.org/docs/16/indexes-index-only-scans.html) · [CREATE INDEX (CONCURRENTLY)](https://www.postgresql.org/docs/16/sql-createindex.html) · [pg_trgm](https://www.postgresql.org/docs/16/pgtrgm.html)
