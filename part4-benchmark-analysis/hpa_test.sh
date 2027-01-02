#!/usr/bin/env bash
# CNF only, with the HPA enabled: ramps the load up and logs replicas over time.
# Usage: ./hpa_test.sh [peak requests per second]
source "$(dirname "$0")/common.sh"
set_target cnf
check_up
PEAK="${1:-400}"
HOLD=120
TOTAL=$((30 + 60 + HOLD + 30))
REPLICAS_CMD="${REPLICAS_CMD:-sudo k3s kubectl -n $K8S_NAMESPACE get deployment $K8S_DEPLOY -o jsonpath={.status.readyReplicas}}"

START=$(date +%s)
echo "$START" > results/hpa_start.txt
k6 run --quiet -e TARGET_URL="$URL" -e TARGET=cnf -e SCENARIO=light -e RAMP=1 -e RATE="$PEAK" \
  -e DURATION="$HOLD" -e OUT=results/hpa_summary.json --out csv=results/hpa_requests.csv benchmark.js &
k=$!
echo "second,replicas" > results/hpa_replicas.csv
while kill -0 "$k" 2>/dev/null && [ $(($(date +%s) - START)) -lt $((TOTAL + 30)) ]; do
  r=$(on_vm "$REPLICAS_CMD" || true)
  echo "$(($(date +%s) - START)),${r:-0}" >> results/hpa_replicas.csv
  sleep 3
done
wait "$k"
echo "Done. Scale-down takes about 5 minutes by default, so it is not captured here."
