#!/usr/bin/env bash
# Everything for the CNF side: load test, recovery test, final charts.
set -e
cd "$(dirname "$0")"
bash check_setup.sh cnf
bash run_benchmarks.sh cnf
bash recovery_test.sh cnf
python3 analyze.py
