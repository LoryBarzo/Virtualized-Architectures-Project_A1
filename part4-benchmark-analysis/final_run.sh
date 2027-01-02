#!/usr/bin/env bash
# Single-laptop mode: baseline, VNF and CNF in one session (about 25 min), so nothing
# differs between them except the setup. Earlier results are kept in a dated folder.
set -euo pipefail
cd "$(dirname "$0")"
K="sudo k3s kubectl"
if ls results/load_*.json >/dev/null 2>&1; then
  old=results_before_$(date +%m%d_%H%M)
  mkdir "$old"; mv results/load_* results/res_* results/idle_* results/recovery_* results/summary.* "$old"/ 2>/dev/null || true
  echo "Earlier results moved to $old/"
fi

echo "=== VNF: K3s off, HAProxy service on"
sudo /usr/local/bin/k3s-killall.sh >/dev/null 2>&1 || true
sudo systemctl restart haproxy
sleep 20
bash check_setup.sh vnf
bash run_benchmarks.sh direct
bash run_benchmarks.sh vnf
bash recovery_test.sh vnf

echo "=== CNF: HAProxy service off, K3s on"
sudo systemctl stop haproxy
sudo systemctl start k3s
for _ in $(seq 60); do $K get nodes 2>/dev/null | grep -q ' Ready' && break; sleep 2; done
$K rollout status deployment/haproxy --timeout=300s
echo "Waiting 90 s for K3s to settle"; sleep 90
bash check_setup.sh cnf
bash run_benchmarks.sh cnf
bash recovery_test.sh cnf
sudo systemctl start haproxy

python3 analyze.py
echo; cat results/summary.md
