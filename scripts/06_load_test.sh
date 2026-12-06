#!/usr/bin/env bash
# =====================================================================
# 06_load_test.sh — 20 concurrent clients: sequential scan vs index scan
# ---------------------------------------------------------------------
# Runs pgbench twice (15 s each) and samples per-core CPU while it runs.
# Requires idx_users_email (created by 02_index_scan.sql).
#
#   CLIENTS=20 DURATION=15 ./06_load_test.sh
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"

CLIENTS="${CLIENTS:-20}"
DURATION="${DURATION:-15}"
OUT="${OUT:-../results/latest}"
PGBENCH="${PGBENCH:-pgbench}"
PGBENCH_DIR="${PGBENCH_DIR:-pgbench}"   # path of the pgbench/*.sql files as seen by $PGBENCH
mkdir -p "$OUT"

for test in seq_scan index_scan; do
  echo "=== $test: $CLIENTS clients, ${DURATION}s ==="
  if [[ -r /proc/stat ]]; then
    python3 cpu_monitor.py "$((DURATION + 1))" > "$OUT/cpu_${test}.tsv" &
    MON=$!
  fi
  $PGBENCH -n -c "$CLIENTS" -j 2 -T "$DURATION" -f "$PGBENCH_DIR/${test}.sql" \
    | tee "$OUT/pgbench_${test}.txt" \
    | grep -E "number of transactions actually processed|latency average|tps"
  if [[ -n "${MON:-}" ]]; then
    wait "$MON"
    awk 'NR>1 { for (i=2; i<=NF; i++) { s[i]+=$i }; n++ }
         END  { printf "avg CPU per core:"; for (i=2; i in s; i++) printf " %.0f%%", s[i]/n; print "" }' \
        "$OUT/cpu_${test}.tsv"
    unset MON
  else
    echo "(no /proc/stat on this host: CPU sampling skipped)"
  fi
  echo
done
