# 🧾 EXPLAIN cheat sheet

## The command to remember

```sql
EXPLAIN (ANALYZE, BUFFERS, VERBOSE, SETTINGS)
SELECT ...;
```

| Option | What it adds |
|---|---|
| *(none)* | the estimated plan only. The query does **not** run |
| `ANALYZE` | **runs the query**; adds actual time, actual rows, loops |
| `BUFFERS` | pages hit / read / dirtied / written per node |
| `VERBOSE` | output columns, schema-qualified names |
| `SETTINGS` | non-default planner settings that influenced the plan |
| `FORMAT JSON` | machine-readable output for tools like visualizers |

> ⚠️ `ANALYZE` executes INSERT/UPDATE/DELETE for real. Wrap them:
> ```sql
> BEGIN;
> EXPLAIN (ANALYZE, BUFFERS) UPDATE orders SET status = 'paid' WHERE id = 42;
> ROLLBACK;
> ```

Enable I/O timing for the session (needs appropriate privileges): `SET track_io_timing = on;`

---

## Anatomy of one plan line

```text
Seq Scan on users  (cost=0.00..237582.40 rows=1 width=55) (actual time=582.661..582.663 rows=1 loops=1)
│                        │         │        │       │                 │         │        │      │
│                        │         │        │       │                 │         │        │      └ times this node ran
│                        │         │        │       │                 │         │        └ actual rows (per loop)
│                        │         │        │       │                 │         └ ms until last row
│                        │         │        │       │                 └ ms until first row
│                        │         │        │       └ estimated avg row size (bytes)
│                        │         │        └ estimated rows
│                        │         └ estimated total cost
│                        └ estimated startup cost
└ node type
```

Read plans **inside-out, bottom-up**: the most indented node runs first and feeds its parent. For nodes with `loops > 1`, multiply time and rows by `loops`.

---

## Node types you'll meet

| Node | Meaning | Usually good when… |
|---|---|---|
| `Seq Scan` | read every page of the table | the query needs most of the table, or the table is tiny |
| `Index Scan` | walk the index, then fetch each heap row | few rows match |
| `Index Only Scan` | answer from the index alone | all needed columns are in the index and pages are all-visible |
| `Bitmap Index Scan` + `Bitmap Heap Scan` | collect TIDs, sort by page, read each page once | a moderate number of rows match |
| `Parallel Seq Scan` + `Gather` | several workers split the scan | big scans on multi-core machines |
| `Nested Loop` | for each outer row, look up inner rows | outer side is small and inner side is indexed |
| `Hash Join` | build a hash table on one side | large, unsorted inputs with equality joins |
| `Merge Join` | merge two sorted inputs | both sides already sorted (e.g. by an index) |
| `Sort` | explicit sort; look for `external merge Disk:` | spills to disk → consider `work_mem` or an index |

---

## Red flags 🚩

| You see | It usually means | Try |
|---|---|---|
| `Rows Removed by Filter: 9999999` | reading lots of rows to keep a few | an index on the filtered column(s) |
| estimated `rows=1`, actual `rows=50000` | stale or insufficient statistics | `ANALYZE table;` · raise the statistics target |
| `Buffers: shared read=...` very high | data not cached / table too big | fewer pages: index, partitioning, narrower queries |
| `Sort Method: external merge  Disk: ...` | sort didn't fit in memory | index matching `ORDER BY` · tune `work_mem` |
| `Seq Scan` inside a `Nested Loop` | repeated full scans | index on the join key |
| `Heap Fetches: 120000` on Index Only Scan | visibility map not up to date | `VACUUM` the table |
| `Recheck Cond` + `lossy` heap blocks | bitmap too big for `work_mem` | more selective filter · `work_mem` |

---

## Buffers, decoded

```text
Buffers: shared hit=26473 read=86109 dirtied=3 written=0
```

| Field | Meaning |
|---|---|
| `shared hit` | page was already in `shared_buffers` |
| `shared read` | page loaded into `shared_buffers` from the OS (page cache **or** disk) |
| `dirtied` | page modified by this query |
| `written` | page written out by this query (e.g. to make room) |
| `temp read/written` | spill files from sorts / hashes that didn't fit in memory |

`total pages × 8 KB ≈ data moved`. Here: 112,582 pages ≈ 880 MB to return one row.

---

## Useful companions

```sql
-- Which queries cost the most overall? (needs the pg_stat_statements extension)
SELECT query, calls, mean_exec_time, total_exec_time, shared_blks_read
FROM pg_stat_statements ORDER BY total_exec_time DESC LIMIT 10;

-- Which tables are scanned sequentially a lot?
SELECT relname, seq_scan, seq_tup_read, idx_scan
FROM pg_stat_user_tables ORDER BY seq_tup_read DESC LIMIT 10;

-- Which indexes are never used? (candidates to drop, after checking replicas and constraints)
SELECT relname, indexrelname, idx_scan, pg_size_pretty(pg_relation_size(indexrelid))
FROM pg_stat_user_indexes WHERE idx_scan = 0 ORDER BY pg_relation_size(indexrelid) DESC;
```

📚 [Using EXPLAIN](https://www.postgresql.org/docs/16/using-explain.html) · [EXPLAIN](https://www.postgresql.org/docs/16/sql-explain.html) · [pg_stat_statements](https://www.postgresql.org/docs/16/pgstatstatements.html) · [Cumulative Statistics System](https://www.postgresql.org/docs/16/monitoring-stats.html)
