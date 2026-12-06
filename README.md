<div align="center">

# 🐘 PostgreSQL Index Performance Lab

### Why your query gets slow as data grows — measured, not guessed

[![PostgreSQL 16](https://img.shields.io/badge/PostgreSQL-16-336791?logo=postgresql&logoColor=white)](https://www.postgresql.org/docs/16/)
[![Docker](https://img.shields.io/badge/Docker-ready-2496ED?logo=docker&logoColor=white)](docker-compose.yml)
[![pgbench](https://img.shields.io/badge/load%20test-pgbench-orange)](https://www.postgresql.org/docs/16/pgbench.html)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

<img src="assets/cover.jpg" alt="Why your query gets slow as your data grows" width="820">

**A reproducible benchmark on a 10-million-row table: sequential scans, planner cost estimation, B-tree indexes, write overhead, composite indexes and `EXPLAIN (ANALYZE, BUFFERS)`.**

▶️ **[Watch the 5-minute video](https://youtu.be/SdfPRgZzN1I?si=nKQNTqJpEZgcQewk
 )** · 📖 **[Concepts deep dive](docs/CONCEPTS.md)** · 🧾 **[EXPLAIN cheat sheet](docs/EXPLAIN_CHEATSHEET.md)** · ✅ **[Indexing checklist](docs/INDEXING_CHECKLIST.md)**

</div>

---

## 📌 TL;DR

| Scenario (10M rows, 880 MB table) | Without index | With the right index | Change |
|---|---:|---:|---:|
| Find 1 user by email | **800 ms** · 112,582 pages | **0.035 ms** · 5 pages | ~22,000× faster |
| 20 concurrent clients, 15 s | **3.5 queries/s** · 5.7 s latency | **35,842 queries/s** · 0.56 ms latency | ~10,000× throughput |
| Insert 1M rows | **1.7 s** (0 indexes) | **10.9 s** (5 indexes) | 6.5× slower writes |
| Orders by user + status, sorted | **201 ms** (no index) · **41.6 ms** (wrong column order) | **0.05 ms** (right order) · 11 pages | column order = 800× |

> **An index isn't free speed: you trade faster reads for slower writes and more storage. Index for your read patterns, not for every column.**

---

## 📚 Table of contents

- [What this lab shows](#-what-this-lab-shows)
- [Quick start](#-quick-start)
- [The experiments](#-the-experiments)
  - [1. How PostgreSQL stores a table](#1-how-postgresql-stores-a-table)
  - [2. The real cost of a sequential scan](#2-the-real-cost-of-a-sequential-scan)
  - [3. How the planner estimates cost](#3-how-the-planner-estimates-cost)
  - [4. The fix: a B-tree index](#4-the-fix-a-b-tree-index)
  - [5. Concurrency: where it really hurts](#5-concurrency-where-it-really-hurts)
  - [6. When PostgreSQL ignores your index](#6-when-postgresql-ignores-your-index)
  - [7. The price of indexes on writes](#7-the-price-of-indexes-on-writes)
  - [8. Composite indexes: column order matters](#8-composite-indexes-column-order-matters)
  - [9. Reading EXPLAIN (ANALYZE, BUFFERS)](#9-reading-explain-analyze-buffers)
- [Results: video run vs re-run](#-results-video-run-vs-re-run)
- [Repository structure](#-repository-structure)
- [Mental model: 4 questions for every slow query](#-mental-model-4-questions-for-every-slow-query)
- [References](#-references)
- [Author](#-author)

---

## 🎯 What this lab shows

Most tutorials stop at *"add an index and it gets faster."* This lab answers **why**, with numbers you can reproduce on your own machine:

- 📦 How a table becomes a file of **8 KB pages**, and why that unit matters
- 💽 What a **sequential scan** costs in **I/O, CPU, memory and concurrency**
- 🧮 How the planner turns pages and rows into a **cost estimate**, and how to recompute it by hand
- 🌳 Why a **B-tree** finds one row among 10 million in **4 levels**
- ⚖️ When an index **doesn't** help, and what it costs on **INSERT / UPDATE / DELETE**
- 🧩 Why **composite index column order** can mean a 800× difference
- 🔍 How to read **`EXPLAIN (ANALYZE, BUFFERS)`** like a performance engineer

---

## 🚀 Quick start

### Option A: Docker (recommended)

```bash
git clone https://github.com/YOUR_GITHUB_USERNAME/postgres-index-performance-lab.git
cd postgres-index-performance-lab

docker compose up -d          # PostgreSQL 16, shared_buffers=256MB, track_io_timing=on
./run_all.sh --docker         # ~5–10 minutes; outputs saved to results/latest/

docker compose down -v        # clean up when done
```

### Option B: your own PostgreSQL 16+

```bash
export PGHOST=localhost PGPORT=5432 PGUSER=postgres PGDATABASE=postgres
./run_all.sh
```

> Needs a superuser (or equivalent) for `CREATE EXTENSION pageinspect` and `track_io_timing`.
> Want a faster first run? Use a smaller table: `psql -v rows=1000000 -f scripts/00_setup.sql`.

### Run a single experiment

```bash
psql -f scripts/01_seq_scan_cost.sql      # sequential scan + cost model
psql -f scripts/02_index_scan.sql         # B-tree index
psql -f scripts/05_composite_index.sql    # column order
```

---

## 🧪 The experiments

### 1. How PostgreSQL stores a table

📄 [`scripts/00_setup.sql`](scripts/00_setup.sql)

PostgreSQL doesn't store a table like a spreadsheet. A table is a **heap file split into fixed 8 KB pages**, and each page holds a header, line pointers and the row versions (tuples). PostgreSQL reads, caches and writes **whole pages**, never single rows. ([Database Page Layout](https://www.postgresql.org/docs/16/storage-page-layout.html))

```
users: 10,000,000 rows  →  880 MB on disk  →  112,582 pages × 8 KB
```

### 2. The real cost of a sequential scan

📄 [`scripts/01_seq_scan_cost.sql`](scripts/01_seq_scan_cost.sql)

```sql
SELECT * FROM users WHERE email = 'user9999999@example.com';
```

With no index, PostgreSQL has no idea where that row lives, so it reads **every page**:

```mermaid
flowchart LR
    A[("SSD / disk<br/>880 MB heap")] -->|"page by page"| B["OS page cache<br/>kernel RAM"]
    B --> C["shared_buffers<br/>PostgreSQL cache"]
    C --> D{{"CPU, for each of 10M tuples:<br/>1. visible to my transaction? (MVCC)<br/>2. does the email match?"}}
    D -->|"9,999,999 rows"| E["🗑️ discarded"]
    D -->|"1 row"| F["✅ returned"]
```

<img src="assets/s03_seqscan.jpg" alt="Sequential scan pipeline" width="720">

The cost lands on four resources at once:

| Resource | What happens |
|---|---|
| **I/O** | 112,582 pages pulled through the storage → OS cache → shared_buffers path (330 ms of I/O wait in our run) |
| **CPU** | 10M visibility checks + 10M string comparisons (~470 ms) |
| **Memory** | 880 MB pushed through RAM and CPU caches, evicting other useful pages |
| **Concurrency** | every other query competes for the same cores and bandwidth |

> 💡 Caching removes **I/O cost**, not **scanning cost**. Even fully cached, the CPU still checks all 10M tuples.

**How much can we scan?** About **1.1 GB/s per process** here: a 10 GB table means ~9 s per lookup, a 100 GB table ~90 s.

### 3. How the planner estimates cost

The planner prices a sequential scan with simple arithmetic using its [cost constants](https://www.postgresql.org/docs/16/runtime-config-query.html):

```
cost = seq_page_cost     × pages   = 1.0    × 112,582     = 112,582
     + cpu_tuple_cost    × rows    = 0.01   × 10,000,000  = 100,000
     + cpu_operator_cost × rows    = 0.0025 × 10,000,000  =  25,000
                                                     total ≈ 237,582
```

The script computes this by hand from `pg_class` and compares it with `EXPLAIN`. They match exactly:

```text
 pages  | est_rows | io_cost | tuple_cost | filter_cost | total_estimated_cost
--------+----------+---------+------------+-------------+----------------------
 112582 | 10000032 |  112582 |  100000.32 |    25000.08 |            237582.40

 Seq Scan on users  (cost=0.00..237582.40 rows=1 width=55)
```

> ⚠️ Cost units are **relative**, not milliseconds. The planner compares plans with them; it doesn't predict time.

### 4. The fix: a B-tree index

📄 [`scripts/02_index_scan.sql`](scripts/02_index_scan.sql)

```sql
CREATE INDEX idx_users_email ON users (email);   -- built in ~4–6 s, 387 MB
```

A B-tree keeps keys **sorted** in a balanced tree. For 10M entries it is only **4 levels deep** (checked with [`pageinspect`](https://www.postgresql.org/docs/16/pageinspect.html)'s `bt_metap`):

```mermaid
flowchart TD
    R["Root (L3)"] --> I2["Internal (L2)"]
    I2 --> I1["Internal (L1)"]
    I1 --> L["Leaf (L0): email → TID"]
    L --> H["Heap page → the row"]
    style R fill:#3fb950,color:#000
    style I2 fill:#3fb950,color:#000
    style I1 fill:#3fb950,color:#000
    style L fill:#3fb950,color:#000
    style H fill:#3fb950,color:#000
```

```text
Index Scan using idx_users_email on users  (cost=0.56..8.58 rows=1)
  Buffers: shared hit=1 read=4
Execution Time: 0.035 ms
```

**5 pages instead of 112,582. 800 ms → 0.035 ms.**

<img src="assets/s06_index.jpg" alt="B-tree lookup path" width="720">

### 5. Concurrency: where it really hurts

📄 [`scripts/06_load_test.sh`](scripts/06_load_test.sh) · [`scripts/cpu_monitor.py`](scripts/cpu_monitor.py)

20 concurrent clients for 15 seconds on a **2-vCPU** server, using [pgbench](https://www.postgresql.org/docs/16/pgbench.html) with per-core CPU sampled from `/proc/stat`:

| | Seq Scan (no index) | Index Scan |
|---|---:|---:|
| Throughput | **3.5 q/s** | **35,842 q/s** |
| Avg latency | **5,699 ms** | **0.56 ms** |
| Queries completed in 15 s | **57** | **537,027** |
| CPU per core | ~99% | ~94% |
| CPU cost per query | ~0.53 core-seconds | ~56 µs |

> 💡 Both runs keep the CPU busy. The difference is whether it does **useful** work.

### 6. When PostgreSQL ignores your index

📄 [`scripts/03_selectivity.sql`](scripts/03_selectivity.sql)

```sql
CREATE INDEX idx_users_age ON users (age);
SELECT * FROM users WHERE age >= 20;     -- matches all 10,000,000 rows
```

```text
Seq Scan on users  (actual rows=10000000)      ← index exists, planner skips it
```

When a query returns most of the table, reading pages **in order** beats jumping between index and heap. The script forces the index (`enable_seqscan = off`) so you can see it is slower: **1.33 s (seq scan) vs 1.72 s (forced index)**. For a selective filter (`age = 42`, ~2.5% of rows), the planner switches to a [Bitmap Index Scan](https://www.postgresql.org/docs/16/indexes-bitmap-scans.html).

> 🎯 Indexes help when you fetch a **small slice** of the table. The crossover depends on row width, caching and physical ordering, and is often just a few percent.

### 7. The price of indexes on writes

📄 [`scripts/04_write_cost.sql`](scripts/04_write_cost.sql)

Every index must be maintained on every write. Same table, 0 / 1 / 3 / 5 secondary indexes:

| Indexes | INSERT 1M rows | UPDATE 200k rows | DELETE 200k rows | Total size |
|---:|---:|---:|---:|---:|
| 0 | 1.66 s | 0.39 s | 0.18 s | 112 MB |
| 1 | 5.02 s | 1.48 s | 0.19 s | 196 MB |
| 3 | 7.39 s | 2.90 s | 0.37 s | 210 MB |
| 5 | **10.85 s** | **2.94 s** | 0.44 s | **301 MB** |

<img src="assets/s09_writes.jpg" alt="Write cost vs number of indexes" width="720">

- **INSERT**: every row adds an entry to every index: **6.5× slower**, **2.7× storage**.
- **UPDATE**: PostgreSQL's MVCC writes a new row version. If no indexed column changes **and** the page has room, a [HOT update](https://www.postgresql.org/docs/16/storage-hot.html) skips index maintenance; otherwise every index gets a new entry.
- **DELETE**: looks cheap only because index cleanup is **deferred to [VACUUM](https://www.postgresql.org/docs/16/routine-vacuuming.html)**. The work still happens later.

### 8. Composite indexes: column order matters

📄 [`scripts/05_composite_index.sql`](scripts/05_composite_index.sql)

```sql
SELECT * FROM orders                      -- 5,000,000 orders
WHERE user_id = 42 AND status = 'pending'
ORDER BY created_at DESC;
```

| Index | Plan | Time | Pages |
|---|---|---:|---:|
| none | Seq Scan | 201.5 ms | 40,651 |
| `(status, created_at, user_id)` | Index Scan, **wrong order** | 41.6 ms | 6,169 |
| `(user_id, status, created_at DESC)` | Index Scan, **right order** | **0.051 ms** | **11** |

<img src="assets/s10_composite.jpg" alt="Composite index column order" width="720">

**Why:** a B-tree sorts by the first column, then the second within it, and so on, like a phone book sorted by *last name, first name*. Put **equality filters first** and the **ORDER BY column last**, and the index both finds and sorts the rows ([Multicolumn Indexes](https://www.postgresql.org/docs/16/indexes-multicolumn.html), [Indexes and ORDER BY](https://www.postgresql.org/docs/16/indexes-ordering.html)).

The catch: the same index **can't** help `WHERE status = 'pending' AND created_at > ...` (no `user_id`), so that query falls back to a Seq Scan (406 ms).

### 9. Reading EXPLAIN (ANALYZE, BUFFERS)

<img src="assets/s11_explain.jpg" alt="EXPLAIN ANALYZE side by side" width="720">

| Look at | What it tells you |
|---|---|
| **Node type** | `Seq Scan`, `Index Scan`, `Index Only Scan`, `Bitmap Heap Scan`… |
| **Rows Removed by Filter** | rows read and thrown away = wasted work |
| **Buffers: shared hit / read** | pages found in shared_buffers vs pages fetched from OS/disk |
| **I/O Timings** | time spent waiting for reads (needs `track_io_timing = on`) |
| **estimated vs actual rows** | big gaps mean stale statistics, so run `ANALYZE` |
| **Execution Time** | the real wall-clock cost |

> ⚠️ `EXPLAIN ANALYZE` **really executes** the statement. For writes:
> ```sql
> BEGIN;
> EXPLAIN (ANALYZE, BUFFERS) DELETE FROM orders WHERE status = 'pending';
> ROLLBACK;
> ```

👉 Full guide: [docs/EXPLAIN_CHEATSHEET.md](docs/EXPLAIN_CHEATSHEET.md)

---

## 📊 Results: video run vs re-run

Every script was run twice on the same kind of machine. Absolute numbers move between runs (caching, background load), **the conclusions don't**. Raw output of the re-run is in [`results/reference-run/`](results/reference-run/).

| Measurement | Video run | Re-run |
|---|---:|---:|
| Seq Scan, single process | 800 ms | 583 ms |
| Seq Scan, 3 parallel workers | 305 ms | 363 ms |
| Index Scan | 0.035 ms | 0.038 ms (exec 0.076 ms) |
| B-tree levels / index size | 4 / 387 MB | 4 / 387 MB |
| Load test: seq scan | 3.5 q/s · 5.7 s | 3.3 q/s · 6.0 s |
| Load test: index scan | 35,842 q/s · 0.56 ms | 33,106 q/s · 0.60 ms |
| INSERT 1M, 0 → 5 indexes | 1.66 s → 10.85 s | 2.04 s → 12.94 s |
| Composite: none / wrong / right | 201 / 41.6 / 0.051 ms | 268 / 66 / 0.125 ms |

**Environment:** PostgreSQL 16.15 · 2 vCPU · 7 GB RAM · Linux · `shared_buffers = 256MB` · `track_io_timing = on` · default planner costs. Your numbers **will** differ. Please open an issue or PR with yours!

---

## 🗂️ Repository structure

```
postgres-index-performance-lab/
├── README.md
├── docker-compose.yml          # PostgreSQL 16 configured like the benchmark
├── run_all.sh                  # runs every experiment, saves outputs
├── scripts/
│   ├── 00_setup.sql            # 10M-row users table + physical size
│   ├── 01_seq_scan_cost.sql    # seq scan + cost model computed by hand
│   ├── 02_index_scan.sql       # B-tree index, depth, lookup
│   ├── 03_selectivity.sql      # when the planner skips an index
│   ├── 04_write_cost.sql       # INSERT/UPDATE/DELETE vs 0/1/3/5 indexes
│   ├── 05_composite_index.sql  # column order in multicolumn indexes
│   ├── 06_load_test.sh         # pgbench: 20 clients, seq vs index
│   ├── cpu_monitor.py          # per-core CPU sampler (/proc/stat)
│   └── pgbench/                # pgbench workload scripts
├── docs/
│   ├── CONCEPTS.md             # deep dive: pages, buffers, MVCC, B-trees, cost model
│   ├── EXPLAIN_CHEATSHEET.md   # how to read query plans
│   └── INDEXING_CHECKLIST.md   # practical do's and don'ts
├── results/reference-run/      # raw output from a verified run
└── assets/                     # images used in this README
```

---

## 🧠 Mental model: 4 questions for every slow query

| # | Question | Look at |
|---|---|---|
| 1️⃣ **I/O** | How much data must be read from storage? | `Buffers: shared read`, `I/O Timings` |
| 2️⃣ **CPU** | How many rows must be checked? | `Rows Removed by Filter`, actual rows |
| 3️⃣ **Memory** | How much must move through RAM and caches? | `shared hit` vs `read`, table size |
| 4️⃣ **Concurrency** | How does it slow down everyone else? | pgbench throughput & latency, CPU per core |

---

## 📖 References

**Official PostgreSQL 16 documentation**
- [Using EXPLAIN](https://www.postgresql.org/docs/16/using-explain.html) · [EXPLAIN command](https://www.postgresql.org/docs/16/sql-explain.html)
- [Planner cost constants (seq_page_cost, cpu_tuple_cost, …)](https://www.postgresql.org/docs/16/runtime-config-query.html)
- [Database page layout](https://www.postgresql.org/docs/16/storage-page-layout.html)
- [Resource consumption (shared_buffers)](https://www.postgresql.org/docs/16/runtime-config-resource.html)
- [Index types](https://www.postgresql.org/docs/16/indexes-types.html) · [B-tree implementation](https://www.postgresql.org/docs/16/btree-implementation.html)
- [Multicolumn indexes](https://www.postgresql.org/docs/16/indexes-multicolumn.html) · [Indexes and ORDER BY](https://www.postgresql.org/docs/16/indexes-ordering.html)
- [Combining multiple indexes (bitmap scans)](https://www.postgresql.org/docs/16/indexes-bitmap-scans.html) · [Index-only scans](https://www.postgresql.org/docs/16/indexes-index-only-scans.html)
- [Heap-Only Tuples (HOT)](https://www.postgresql.org/docs/16/storage-hot.html) · [Routine vacuuming](https://www.postgresql.org/docs/16/routine-vacuuming.html)
- [MVCC introduction](https://www.postgresql.org/docs/16/mvcc-intro.html)
- [pgbench](https://www.postgresql.org/docs/16/pgbench.html) · [pageinspect](https://www.postgresql.org/docs/16/pageinspect.html)

**Going deeper**
- [PostgreSQL B-tree source README (nbtree)](https://github.com/postgres/postgres/blob/REL_16_STABLE/src/backend/access/nbtree/README): how the B-tree implementation handles concurrency, page splits and deduplication
- [Use The Index, Luke](https://use-the-index-luke.com/): a free, developer-focused guide to SQL indexing

---

## 👤 Author

**Piyush Singh**, Software Engineer

[![GitHub](https://img.shields.io/badge/GitHub-piyushsingh022002-181717?logo=github)](https://github.com/piyushsingh022002)
[![Portfolio](https://img.shields.io/badge/Portfolio-Visit-0A66C2?logo=googlechrome&logoColor=white)](portfoliopiyushsingh.vercel.app)
[![LinkedIn](https://img.shields.io/badge/LinkedIn-Connect-0A66C2?logo=linkedin&logoColor=white)](https://www.linkedin.com/in/piyushsingh02?utm_source=share_via&utm_content=profile&utm_medium=member_ios)
[![YouTube](https://img.shields.io/badge/YouTube-Watch-FF0000?logo=youtube&logoColor=white)](https://youtu.be/SdfPRgZzN1I?si=nKQNTqJpEZgcQewk)

If this helped you understand PostgreSQL a little better, a ⭐ on the repo is appreciated!

## 📄 License

[MIT](LICENSE): use it, fork it, run it in your team's brown-bag session.
