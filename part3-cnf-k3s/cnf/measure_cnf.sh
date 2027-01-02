#!/usr/bin/env bash
set -euo pipefail

# Measure HAProxy rollout and Pod recovery times on a single K3s node.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULT_DIR="$SCRIPT_DIR/results"
RESULT_FILE="$RESULT_DIR/cnf_results.csv"
RUN_COUNT=10
TIMEOUT_MS=30000
MODE=${1:---check}

die() {
    echo "ERROR: $*" >&2
    exit 1
}

if [[ $# -gt 1 || ( "$MODE" != "--check" && "$MODE" != "--run" ) ]]; then
    die "Usage: sudo bash measure_cnf.sh [--check|--run]"
fi

if [[ $EUID -ne 0 ]]; then
    die "Run with sudo on the CNF VM."
fi

for cmd in k3s curl date sleep python3; do
    if ! command -v "$cmd" >/dev/null; then
        die "Missing $cmd"
    fi
done

run_kubectl() {
    k3s kubectl -n default --request-timeout=5s "$@"
}

now_ms() {
    date +%s%3N
}

http_status() {
    curl -sS --noproxy '*' --connect-timeout 1 --max-time 2 \
        -o /dev/null -w '%{http_code}' "$HEALTH_URL" 2>/dev/null || true
}

ready_endpoints() {
    # An EndpointSlice can have null endpoints while Kubernetes replaces a Pod.
    run_kubectl get endpointslices.discovery.k8s.io -l kubernetes.io/service-name=haproxy -o json |
        python3 -c '
import json
import sys

data = json.load(sys.stdin)
seen = set()
for item in data["items"]:
    for ep in item.get("endpoints") or []:
        cond = ep.get("conditions") or {}
        if cond.get("ready") is not True or cond.get("terminating") is True:
            continue
        ref = ep.get("targetRef") or {}
        if ref.get("kind") != "Pod" or not ref.get("uid") or not ref.get("name"):
            sys.exit("Unexpected ready endpoint without a Pod name and UID.")
        if ref["uid"] not in seen:
            print(ref["name"], ref["uid"])
            seen.add(ref["uid"])
'
}

check_single_replica() {
    local state pod_info uid rs owner tries

    # Deployment status can lag behind EndpointSlice updates.
    for tries in {1..20}; do
        state=$(run_kubectl get deployment haproxy \
            -o jsonpath='{.metadata.uid}{" "}{.spec.replicas}{" "}{.status.readyReplicas}')
        if [[ "$state" == "$DEPLOY_UID 1 1" ]]; then
            break
        fi
        if [[ "$state" != "$DEPLOY_UID 1 "* ]]; then
            die "Need one desired replica. Stop load and wait for HPA."
        fi
        sleep 0.25
    done

    if [[ "$state" != "$DEPLOY_UID 1 1" ]]; then
        die "Wait for a stable, single Ready replica."
    fi

    # Verify the Pod and its ReplicaSet belong to the measured Deployment.
    pod_info=$(run_kubectl get pod "$POD_NAME" \
        -o jsonpath='{.metadata.uid}{" "}{.metadata.ownerReferences[?(@.controller==true)].name}')
    read -r uid rs <<<"$pod_info"
    if [[ "$uid" != "$POD_UID" || "$rs" != haproxy-* ]]; then
        die "Pod identity changed."
    fi

    owner=$(run_kubectl get replicaset "$rs" \
        -o jsonpath='{.metadata.ownerReferences[?(@.controller==true)].uid}')
    if [[ "$owner" != "$DEPLOY_UID" ]]; then
        die "Unexpected ReplicaSet owner."
    fi
}

wait_for_new_pod() {
    local started_at=$1
    local old_uid=$2
    local phase=$3
    local ready elapsed name uid status

    # Wait for the new Pod to be the only ready endpoint before probing the Service.
    while (( $(now_ms) - started_at < TIMEOUT_MS )); do
        ready=$(ready_endpoints)
        if [[ "$ready" != *$'\n'* && "$ready" == haproxy-* ]]; then
            read -r name uid <<<"$ready"
            if [[ -n "$uid" && "$uid" != "$old_uid" ]]; then
                status=$(http_status)
                elapsed=$(( $(now_ms) - started_at ))
                if [[ "$status" == "200" ]] && (( elapsed <= TIMEOUT_MS )); then
                    POD_NAME=$name
                    POD_UID=$uid
                    ELAPSED_MS=$elapsed
                    echo "Run $run: $phase ${ELAPSED_MS} ms ($POD_NAME)"
                    return 0
                fi
            fi
        fi
        sleep 0.02
    done

    die "Run $run: $phase timeout after ${TIMEOUT_MS} ms. Check Pods, EndpointSlices and /health."
}

# Verify the lab node, NodePort and current Pod before changing the Deployment.
nodes=$(run_kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
if [[ "$nodes" != "cnf-k3s" ]]; then
    die "Expected only the lab node cnf-k3s, found: $nodes"
fi

node_ip=$(run_kubectl get node cnf-k3s -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
if [[ ! "$node_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    die "Expected one IPv4 InternalIP."
fi

port=$(run_kubectl get service haproxy -o jsonpath='{.spec.ports[?(@.name=="http")].nodePort}')
if [[ "$port" != "30080" ]]; then
    die "Expected NodePort 30080."
fi
HEALTH_URL="http://$node_ip:$port/health"

DEPLOY_UID=$(run_kubectl get deployment haproxy -o jsonpath='{.metadata.uid}')
ready=$(ready_endpoints)
if [[ -z "$DEPLOY_UID" || "$ready" == *$'\n'* || "$ready" != haproxy-* ]]; then
    die "Expected one ready HAProxy endpoint."
fi

read -r POD_NAME POD_UID <<<"$ready"
check_single_replica
if [[ "$(http_status)" != "200" ]]; then
    die "Health check failed at $HEALTH_URL"
fi

echo "Preflight OK: default/haproxy, $POD_NAME, $HEALTH_URL"
if [[ "$MODE" == "--check" ]]; then
    echo "No changes. --run briefly interrupts this lab Service."
    exit 0
fi

mkdir -p "$RESULT_DIR"
if [[ -e "$RESULT_FILE" ]]; then
    mv -- "$RESULT_FILE" "$RESULT_DIR/cnf_results-$(date +%Y%m%d-%H%M%S)-$$.csv"
fi
echo "run,startup_ms,recovery_ms" > "$RESULT_FILE"

for run in $(seq 1 "$RUN_COUNT"); do
    check_single_replica
    startup_start=$(now_ms)
    run_kubectl rollout restart deployment/haproxy >/dev/null
    wait_for_new_pod "$startup_start" "$POD_UID" startup
    startup_ms=$ELAPSED_MS

    check_single_replica
    recovery_start=$(now_ms)
    run_kubectl delete pod "$POD_NAME" --wait=false >/dev/null
    wait_for_new_pod "$recovery_start" "$POD_UID" recovery
    recovery_ms=$ELAPSED_MS

    check_single_replica
    echo "$run,$startup_ms,$recovery_ms" >> "$RESULT_FILE"
done

echo "Results written to $RESULT_FILE"
