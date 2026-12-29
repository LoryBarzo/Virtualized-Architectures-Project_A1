#!/usr/bin/env bash
set -euo pipefail

# Measure HAProxy startup and crash-recovery times.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULT_DIR="$SCRIPT_DIR/results"
RESULT_FILE="$RESULT_DIR/vnf_results.csv"
HEALTH_URL="http://localhost:8080/health"
RUN_COUNT=10
TIMEOUT_MS=30000

if [[ $EUID -ne 0 ]]; then
    echo "Run this script with sudo."
    exit 1
fi

mkdir -p "$RESULT_DIR"
echo "run,startup_ms,recovery_ms" > "$RESULT_FILE"

now_ms() {
    date +%s%3N
}

http_status() {
    curl -sS --connect-timeout 1 --max-time 2 \
        -o /dev/null -w '%{http_code}' "$HEALTH_URL" 2>/dev/null || echo "000"
}

wait_for_health() {
    local started_at=$1
    local elapsed status

    while true; do
        status=$(http_status)
        if [[ "$status" == "200" ]]; then
            elapsed=$(( $(now_ms) - started_at ))
            echo "$elapsed"
            return 0
        fi

        elapsed=$(( $(now_ms) - started_at ))
        if (( elapsed >= TIMEOUT_MS)); then
            return 1
        fi
        sleep 0.02
    done
}

wait_for_recovery() {
    local started_at=$1
    local old_pid=$2
    local elapsed status current_pid

    while true; do
        current_pid=$(systemctl show haproxy --property=MainPID --value)
        status=$(http_status)
        if [[ "$current_pid" != "0" && "$current_pid" != "$old_pid" && "$status" == "200" ]]; then
            elapsed=$(( $(now_ms) - started_at ))
            echo "$elapsed"
            return 0
        fi

        elapsed=$(( $(now_ms) - started_at ))
        if (( elapsed >= TIMEOUT_MS)); then
            return 1
        fi
        sleep 0.02
    done
}

for run in $(seq 1 "$RUN_COUNT"); do
    # Prevent systemd's start limit from blocking repeated crash-recovery runs.
    systemctl reset-failed haproxy
    startup_start=$(now_ms)
    systemctl restart haproxy

    if ! startup_ms=$(wait_for_health "$startup_start"); then
        echo "Run $run: startup health check timed out" >&2
        exit 1
    fi

    main_pid=$(systemctl show haproxy --property=MainPID --value)
    if [[ -z "$main_pid" || "$main_pid" == "0" ]]; then
        echo "Run $run: cannot find the HAProxy process" >&2
        exit 1
    fi

    recovery_start=$(now_ms)
    kill -9 "$main_pid"

    if ! recovery_ms=$(wait_for_recovery "$recovery_start" "$main_pid"); then
        echo "Run $run: recovery health check timed out" >&2
        exit 1
    fi

    echo "$run,$startup_ms,$recovery_ms" >> "$RESULT_FILE"
done

echo "Results written to $RESULT_FILE"
