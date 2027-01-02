#!/usr/bin/env bash
# Checks everything the tests need, without changing anything.
# Usage: bash check_setup.sh vnf|cnf
source "$(dirname "$0")/common.sh"
set_target "${1:-vnf}"
bad=0
t() { # label, command
  if out=$(eval "$2" 2>&1); then echo "  OK    $1"
  else echo "  FAIL  $1"; echo "$out" | tail -2 | sed 's/^/          /'; bad=1; fi
}
echo "Tools on this machine"
for c in k6 psql python3 curl ssh; do t "$c" "command -v $c"; done
t "matplotlib" "python3 -c 'import matplotlib'"
echo "Backend"
t "backend answers at $DIRECT_URL" "curl -fsS -m 5 $DIRECT_URL/health"
t "database reachable, cdrs table exists" "psql '$DATABASE_URL' -Atc 'select count(*) from cdrs'"
echo "$TARGET"
t "HAProxy answers at $URL" "curl -fsS -m 5 $URL/health"
t "SSH login without password" "on_vm true"
t "sudo without password" "on_vm 'sudo -n true'"
t "haproxy process running" "on_vm 'pgrep -x haproxy'"
if [ "$TARGET" = cnf ]; then
  t "deployment $K8S_DEPLOY exists" "on_vm 'sudo -n k3s kubectl -n $K8S_NAMESPACE get deployment $K8S_DEPLOY'"
fi
specs=$(on_vm 'echo "$(nproc) vCPU, $(awk "/MemTotal/{printf \"%.0f\", \$2/1024}" /proc/meminfo) MB RAM"' 2>/dev/null || echo unknown)
echo "$specs" > "results/specs_$TARGET.txt"
echo "VM size: $specs  (must match for vnf and cnf)"
if [ $bad = 0 ]; then echo "All good, ready to test."; else echo "Fix the FAIL lines first."; exit 1; fi
