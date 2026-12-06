# Contributing

Contributions are welcome, especially **your own benchmark numbers**.

## Share your results

1. Run the lab: `docker compose up -d && ./run_all.sh --docker`
2. Open an issue titled **"Results: <CPU> / <RAM> / <storage>"** and include:
   - PostgreSQL version, CPU cores, RAM, storage type (NVMe / SATA SSD / HDD / cloud volume)
   - `shared_buffers` and any non-default settings
   - The summary lines from `results/latest/` (seq vs index timings, pgbench tps, write-cost table)

## Add an experiment

Ideas: BRIN on time-series data, GIN on JSONB, partial and covering indexes, `random_page_cost` tuning, partitioning.

- Add a numbered script in `scripts/` that is **idempotent** (safe to run twice) and cleans up after itself.
- Use `EXPLAIN (ANALYZE, BUFFERS)` and print a short `\echo` header before each step.
- Wire it into `run_all.sh` and explain the concept in `docs/CONCEPTS.md` with a link to the official docs.

## Style

- SQL keywords in UPPER CASE, identifiers in snake_case.
- Every claim in the docs should link to the PostgreSQL documentation or be backed by a script in this repo.
