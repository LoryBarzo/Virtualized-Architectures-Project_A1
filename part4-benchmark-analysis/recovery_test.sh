#!/usr/bin/env bash
# Kills HAProxy under steady traffic and measures downtime as clients see it.
# Usage: ./recovery_test.sh vnf | cnf | cnf-delete
#   vnf / cnf    same command on both: kill -9 of the haproxy process on the VM
#   cnf-delete   extra test: force-delete the pod
source "$(dirname "$0")/common.sh"
MODE="${1:-}"
set_target "${MODE%-delete}"
[ "$TARGET" != direct ] || { echo "Use vnf, cnf or cnf-delete"; exit 1; }
K="sudo k3s kubectl -n $K8S_NAMESPACE"
KILL="${KILL_CMD:-sudo pkill -9 -x haproxy}"
[ "$MODE" != cnf-delete ] || KILL="$K delete pod --force --grace-period=0 \$($K get pod -o name | grep '^pod/$K8S_DEPLOY-' | cut -d/ -f2)"

for run in $(seq "$RUNS"); do
  # Fresh pod each time, otherwise repeated kills hit Kubernetes' CrashLoopBackOff
  # delay (10 s, 20 s, 40 s...) and only the first run would be fair.
  if [ "$TARGET" = cnf ] && [ -z "${SKIP_ROLLOUT:-}" ]; then
    on_vm "$K rollout restart deployment/$K8S_DEPLOY && $K rollout status deployment/$K8S_DEPLOY --timeout=120s"
  fi
  sleep 10
  check_up
  python3 probe.py --url "$URL/openapi.json" --out "results/recovery_${MODE}_run${run}.json" &
  p=$!
  sleep 5
  on_vm "$KILL" || echo "WARNING: the kill command returned an error, check this run"
  wait "$p"
done
