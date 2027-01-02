#!/usr/bin/env bash
# Main comparison. Usage: ./run_benchmarks.sh vnf|cnf|direct
source "$(dirname "$0")/common.sh"
set_target "${1:-}"
check_up

if [ "$HOST" != none ]; then
  echo "[$TARGET] idle CPU/RAM (30 s)"
  sample 30 > "results/idle_${TARGET}.csv"
fi

one_run() { # scenario rate run
  local name="${TARGET}_$1_$2_run$3" pid=""
  reset_db
  # Warm-up, not recorded
  k6 run --quiet -e TARGET_URL="$URL" -e SCENARIO="$1" -e RATE="$2" -e DURATION=10 benchmark.js >/dev/null
  echo "[$name]"
  if [ "$HOST" != none ]; then sample "$DURATION" > "results/res_${name}.csv" & pid=$!; fi
  k6 run --quiet -e TARGET_URL="$URL" -e TARGET="$TARGET" -e SCENARIO="$1" -e RATE="$2" \
    -e RUN="$3" -e DURATION="$DURATION" -e OUT="results/load_${name}.json" benchmark.js
  [ -z "$pid" ] || wait "$pid"
  sleep "$PAUSE"
}

for run in $(seq "$RUNS"); do
  for r in $CDR_RATES;   do one_run cdr   "$r" "$run"; done
  for r in $LIGHT_RATES; do one_run light "$r" "$run"; done
done
echo "Done. Results are in results/"
