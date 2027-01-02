#!/usr/bin/env bash
# Everything for the VNF side: baseline, load test, recovery test.
set -e
cd "$(dirname "$0")"
bash check_setup.sh vnf
bash run_benchmarks.sh direct
bash run_benchmarks.sh vnf
bash recovery_test.sh vnf
python3 analyze.py
