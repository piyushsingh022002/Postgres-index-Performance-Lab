# Reference run

Raw output from a full `./run_all.sh` run used to verify every script in this repo.

- PostgreSQL 16 · 2 vCPU · ~7 GB RAM · Linux
- `shared_buffers = 256MB`, `track_io_timing = on`, `max_connections = 200`
- Default planner cost settings

Numbers differ slightly from the video (cache state, background load); the conclusions are the same. See the comparison table in the main README.

| File | Experiment |
|---|---|
| `00_setup.txt` | table creation, rows, size, pages |
| `01_seq_scan_cost.txt` | hand-computed cost model vs EXPLAIN, seq scan (serial + parallel) |
| `02_index_scan.txt` | index build, size, B-tree depth, index lookup |
| `03_selectivity.txt` | seq scan chosen despite an index; bitmap scan; forced index |
| `04_write_cost.txt` | INSERT / UPDATE / DELETE vs number of indexes |
| `05_composite_index.txt` | no index vs wrong vs right column order |
| `06_load_test.txt`, `pgbench_*.txt` | 20-client pgbench runs |
| `cpu_*.tsv` | per-core CPU utilisation sampled every 0.5 s during each pgbench run |
