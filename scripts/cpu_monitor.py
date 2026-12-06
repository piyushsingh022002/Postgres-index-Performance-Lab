#!/usr/bin/env python3
"""Sample per-core CPU utilisation from /proc/stat (Linux only, no dependencies).

Usage:
    python3 cpu_monitor.py <seconds> [interval]  > cpu.tsv

Prints one line per interval: elapsed_seconds  core0_%  core1_%  ...
Run it alongside pgbench to see how hard each core works during a load test.
"""
import sys
import time


def snapshot():
    cores = {}
    with open("/proc/stat") as f:
        for line in f:
            if line.startswith("cpu") and line[3] != " ":
                parts = line.split()
                values = list(map(int, parts[1:]))
                idle = values[3] + values[4]          # idle + iowait
                cores[parts[0]] = (sum(values), idle)
    return cores


def main():
    duration = float(sys.argv[1]) if len(sys.argv) > 1 else 15
    interval = float(sys.argv[2]) if len(sys.argv) > 2 else 0.5
    names = sorted(snapshot(), key=lambda c: int(c[3:]))
    print("elapsed_s\t" + "\t".join(f"{n}_%" for n in names), flush=True)
    prev, start = snapshot(), time.time()
    while time.time() - start < duration:
        time.sleep(interval)
        cur = snapshot()
        row = []
        for n in names:
            total = cur[n][0] - prev[n][0]
            idle = cur[n][1] - prev[n][1]
            row.append(f"{100 * (1 - idle / total) if total else 0:.1f}")
        print(f"{time.time() - start:.1f}\t" + "\t".join(row), flush=True)
        prev = cur


if __name__ == "__main__":
    main()
