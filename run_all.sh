#!/usr/bin/env bash
# =====================================================================
# run_all.sh — run the whole lab end to end and save every output
# ---------------------------------------------------------------------
# Option A (Docker, recommended):
#     docker compose up -d
#     ./run_all.sh --docker
#
# Option B (your own PostgreSQL 16+, needs superuser for pageinspect):
#     export PGHOST=localhost PGPORT=5432 PGUSER=postgres PGDATABASE=postgres
#     ./run_all.sh
#
# Outputs go to results/latest/. Total runtime: roughly 5–10 minutes.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"
OUT="results/latest"
mkdir -p "$OUT"

if [[ "${1:-}" == "--docker" ]]; then
  PSQL="docker compose exec -T db psql -U postgres -d lab -v ON_ERROR_STOP=1"
  SQL_DIR="/lab/scripts"
  export PGBENCH="docker compose exec -T -e PGDATABASE=lab db pgbench -U postgres"
  export PGBENCH_DIR="/lab/scripts/pgbench"
else
  PSQL="psql -v ON_ERROR_STOP=1"
  SQL_DIR="scripts"
fi

run() {
  local file="$1"
  echo ">>> $file"
  $PSQL -f "$SQL_DIR/$file" 2>&1 | tee "$OUT/${file%.sql}.txt"
  echo
}

run 00_setup.sql
run 01_seq_scan_cost.sql
run 02_index_scan.sql
run 03_selectivity.sql
OUT="$(pwd)/$OUT" ./scripts/06_load_test.sh | tee "$OUT/06_load_test.txt"
run 04_write_cost.sql
run 05_composite_index.sql

echo "Done. All outputs are in $OUT/"
