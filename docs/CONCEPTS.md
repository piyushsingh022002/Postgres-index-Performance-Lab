# 📖 Concepts: what happens under the hood

This is the "why" behind every number in the lab. Each section links to the script that demonstrates it and to the official documentation.

- [1. Pages: the unit of everything](#1-pages-the-unit-of-everything)
- [2. The buffer manager and two layers of cache](#2-the-buffer-manager-and-two-layers-of-cache)
- [3. Anatomy of a sequential scan](#3-anatomy-of-a-sequential-scan)
- [4. MVCC: why checking a row isn't just a comparison](#4-mvcc-why-checking-a-row-isnt-just-a-comparison)
- [5. The planner's cost model](#5-the-planners-cost-model)
- [6. B-tree indexes](#6-b-tree-indexes)
- [7. Selectivity: when an index loses](#7-selectivity-when-an-index-loses)
- [8. Write amplification, HOT updates and VACUUM](#8-write-amplification-hot-updates-and-vacuum)
- [9. Composite indexes and the leftmost-prefix rule](#9-composite-indexes-and-the-leftmost-prefix-rule)
- [10. Concurrency: why one slow query becomes an outage](#10-concurrency-why-one-slow-query-becomes-an-outage)

---

## 1. Pages: the unit of everything

A PostgreSQL table is stored as a **heap file** on disk (split into 1 GB segment files), divided into fixed-size **pages** (also called *blocks*) of **8 KB** by default.

```
┌──────────────────────────── 8 KB page ────────────────────────────┐
│ PageHeader (24 B): LSN, checksum, free-space pointers              │
├────────────────────────────────────────────────────────────────────┤
│ Line pointers (ItemId) →  [1][2][3][4] …          grows downward   │
│                                                                    │
│                         free space                                 │
│                                                                    │
│ … tuple 4 | tuple 3 | tuple 2 | tuple 1          ← grows upward    │
└────────────────────────────────────────────────────────────────────┘
```

Why it matters: PostgreSQL **reads, caches, locks and writes whole pages**. When you ask for one 55-byte row, at least one 8 KB page moves. Performance therefore scales with **pages touched**, not rows returned. That's why `Buffers:` in `EXPLAIN` is the most honest metric you have.

| Units | Value |
|---|---|
| 1 page | 8 KB |
| 128 pages | 1 MB |
| 131,072 pages | 1 GB |
| Our `users` table | 880 MB = **112,582 pages** |

📄 Demo: [`00_setup.sql`](../scripts/00_setup.sql) · 📚 [Database Page Layout](https://www.postgresql.org/docs/16/storage-page-layout.html)

---

## 2. The buffer manager and two layers of cache

```mermaid
flowchart LR
    Q["Query executor<br/>needs page N"] --> SB{"In shared_buffers?"}
    SB -->|"yes → shared hit"| USE["use cached page"]
    SB -->|"no → shared read"| OS{"In OS page cache?"}
    OS -->|"yes"| COPY["copy from kernel RAM<br/>(fast, still counted as read)"]
    OS -->|"no"| DISK["physical read from SSD/disk<br/>(slowest)"]
```

- **`shared_buffers`**: PostgreSQL's own page cache (256 MB in this lab).
- **OS page cache**: the kernel also caches file contents in free RAM.

So `Buffers: shared read=86109` means *"not in shared_buffers"*, **not necessarily** *"read from disk"*. Turn on `track_io_timing` to see how long those reads really took.

> A large sequential scan uses a small **ring buffer** instead of flooding `shared_buffers`, so one big scan doesn't evict everyone else's hot pages. That's also why repeated scans of a big table rarely become 100% `shared hit`.

📚 [Resource Consumption: shared_buffers](https://www.postgresql.org/docs/16/runtime-config-resource.html)

---

## 3. Anatomy of a sequential scan

For `SELECT * FROM users WHERE email = '...'` with no index:

1. **Fetch** page 0, 1, 2 … 112,581 through the buffer manager.
2. For **every tuple** on every page:
   - locate it via its line pointer,
   - check **visibility** (MVCC, next section),
   - extract `email`, run the `=` operator,
   - keep or discard.
3. Return the 1 match. `Rows Removed by Filter: 9999999`.

In our run, **330 ms** went to waiting for I/O and **~470 ms** to CPU work. Caching can remove the first part; **nothing removes the second** except reading fewer rows.

Sequential reads are actually the *most efficient* kind of I/O: the OS reads ahead, and SSDs and disks love contiguous requests. A sequential scan isn't bad in itself. **Reading 880 MB to return one row** is the problem.

📄 Demo: [`01_seq_scan_cost.sql`](../scripts/01_seq_scan_cost.sql)

---

## 4. MVCC: why checking a row isn't just a comparison

PostgreSQL uses **Multi-Version Concurrency Control**: an `UPDATE` writes a **new row version** and leaves the old one in place until `VACUUM` removes it. Each tuple carries `xmin` (the transaction that created it) and `xmax` (the one that deleted or replaced it).

So a scan must ask, for **every** tuple: *"is this version visible to my snapshot?"* That's extra CPU per row, and dead versions add pages to scan, which is one reason bloated tables get slower.

📚 [MVCC Introduction](https://www.postgresql.org/docs/16/mvcc-intro.html)

---

## 5. The planner's cost model

The planner doesn't run candidate plans. It **estimates** each one in abstract *cost units* and picks the cheapest. The core constants:

| Setting | Default | Meaning |
|---|---:|---|
| `seq_page_cost` | 1.0 | read one page sequentially |
| `random_page_cost` | 4.0 | read one page non-sequentially (an index → heap jump) |
| `cpu_tuple_cost` | 0.01 | process one row |
| `cpu_index_tuple_cost` | 0.005 | process one index entry |
| `cpu_operator_cost` | 0.0025 | evaluate one operator / function |

Seq scan estimate for our table:

```
112,582 × 1.0  +  10,000,000 × 0.01  +  10,000,000 × 0.0025  =  237,582
```

…which is exactly the `cost=0.00..237582.40` in `EXPLAIN`. The estimates come from statistics in `pg_class` (`relpages`, `reltuples`) and `pg_statistic`, refreshed by `ANALYZE`. **Stale statistics → wrong row estimates → wrong plan.**

> On SSDs many teams lower `random_page_cost` (e.g. 1.1–2.0), which makes the planner more willing to use indexes. Measure before changing it.

📚 [Planner Cost Constants](https://www.postgresql.org/docs/16/runtime-config-query.html) · [Using EXPLAIN](https://www.postgresql.org/docs/16/using-explain.html)

---

## 6. B-tree indexes

A B-tree index is a separate, **sorted**, **balanced** tree of `(key → TID)` entries, where a **TID** is the row's physical address `(page, line pointer)`.

```mermaid
flowchart TD
    R["Root page<br/>a … m … z"] --> A["Internal"] & B["Internal"] & C["Internal"]
    B --> B1["Internal"] & B2["Internal"]
    B2 --> L1["Leaf: keys → TIDs"] & L2["Leaf: keys → TIDs"]
    L2 --> H["Heap page (42, 7) → row"]
```

- Each page holds **hundreds** of keys, so the tree is very **wide and shallow**: 10M emails fit in **4 levels**. Doubling the data rarely adds a level, so lookups grow **logarithmically**, not linearly.
- Lookup = root → internal → internal → leaf → heap = **~5 page reads**.
- Leaves are linked left-to-right, so **range scans** (`BETWEEN`, `>`, `ORDER BY`) walk sideways cheaply.
- If every column the query needs is in the index (and pages are all-visible), PostgreSQL can skip the heap entirely: an **Index Only Scan**.

You can verify the depth yourself: `SELECT level + 1 FROM bt_metap('idx_users_email');`

📄 Demo: [`02_index_scan.sql`](../scripts/02_index_scan.sql) · 📚 [B-Tree Implementation](https://www.postgresql.org/docs/16/btree-implementation.html) · [nbtree README](https://github.com/postgres/postgres/blob/REL_16_STABLE/src/backend/access/nbtree/README) · [Index-Only Scans](https://www.postgresql.org/docs/16/indexes-index-only-scans.html)

---

## 7. Selectivity: when an index loses

**Selectivity** = the fraction of rows a condition returns.

| Query returns | Best plan, usually |
|---|---|
| a handful of rows | **Index Scan** |
| a few % of rows | **Bitmap Index Scan → Bitmap Heap Scan** (collect TIDs, sort by page, read each page once) |
| most of the table | **Seq Scan** |

Each index hit can cost a **random** heap page read. Fetch 10M rows through an index and you do millions of random reads **plus** read the whole index, which is slower than one sequential pass. In the lab, forcing the index for `age >= 20` took **1.72 s vs 1.33 s** for the seq scan the planner chose.

The crossover point depends on row width, caching, `random_page_cost`, and **correlation** (how closely the physical row order follows the index order; see `pg_stats.correlation`).

📄 Demo: [`03_selectivity.sql`](../scripts/03_selectivity.sql) · 📚 [Combining Multiple Indexes](https://www.postgresql.org/docs/16/indexes-bitmap-scans.html)

---

## 8. Write amplification, HOT updates and VACUUM

Every index is a second data structure to keep in sync.

| Operation | Heap work | Index work |
|---|---|---|
| **INSERT** | write one tuple | add an entry to **every** index (B-tree page splits included) |
| **UPDATE** | write a **new** tuple version (MVCC) | add entries to every index, **unless** it's a HOT update |
| **DELETE** | mark tuple dead (`xmax`) | nothing now; **VACUUM** removes index entries later |

**HOT (Heap-Only Tuple) updates:** if the update changes **no indexed column** *and* the new version fits **on the same page**, PostgreSQL chains it from the old version and skips all index maintenance. Indexing a frequently-updated column disables HOT for those updates. Leaving free space with `fillfactor < 100` makes HOT more likely.

Lab result: 1M inserts went from **1.66 s → 10.85 s** (0 → 5 indexes), with **2.7× the storage**. More indexes also mean more WAL, bigger backups, slower replicas and more VACUUM work.

📄 Demo: [`04_write_cost.sql`](../scripts/04_write_cost.sql) · 📚 [Heap-Only Tuples](https://www.postgresql.org/docs/16/storage-hot.html) · [Routine Vacuuming](https://www.postgresql.org/docs/16/routine-vacuuming.html)

---

## 9. Composite indexes and the leftmost-prefix rule

An index on `(a, b, c)` is sorted by `a`, then by `b` within each `a`, then by `c`, like a phone book sorted by *(last name, first name)*.

- ✅ Efficient for `a = ?`, `a = ? AND b = ?`, `a = ? AND b = ? ORDER BY c`
- ⚠️ Weak for `b = ?` alone. PostgreSQL may still scan the whole index, but it can't jump straight to the rows.
- 🎯 Rule of thumb: **equality columns first**, then **range / ORDER BY columns**.

| Index on 5M orders | Query: `user_id = 42 AND status = 'pending' ORDER BY created_at DESC` |
|---|---|
| none | 201.5 ms · 40,651 pages |
| `(status, created_at, user_id)` | 41.6 ms · 6,169 pages: walks every *pending* order to find user 42 |
| `(user_id, status, created_at DESC)` | **0.051 ms · 11 pages**: jumps straight to user 42's pending orders, already sorted |

📄 Demo: [`05_composite_index.sql`](../scripts/05_composite_index.sql) · 📚 [Multicolumn Indexes](https://www.postgresql.org/docs/16/indexes-multicolumn.html) · [Indexes and ORDER BY](https://www.postgresql.org/docs/16/indexes-ordering.html)

---

## 10. Concurrency: why one slow query becomes an outage

Each PostgreSQL connection is a separate **process**. With 20 clients on 2 cores, 20 full scans compete for **2 CPUs**, memory bandwidth and I/O:

| 20 clients, 15 s, 2 vCPU | Seq Scan | Index Scan |
|---|---:|---:|
| Throughput | 3.5 q/s | 35,842 q/s |
| Average latency | 5,699 ms | 0.56 ms |
| CPU per query | ~0.53 core-seconds | ~56 µs |

Latency = **service time + queueing time**. Once the CPUs are saturated, every new request waits behind the others, so latency explodes even though each query is "only" 800 ms alone. A single missing index can starve **unrelated** queries on the same server.

📄 Demo: [`06_load_test.sh`](../scripts/06_load_test.sh) · 📚 [pgbench](https://www.postgresql.org/docs/16/pgbench.html)
