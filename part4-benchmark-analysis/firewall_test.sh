#!/usr/bin/env bash
# Single-laptop mode: Part 2's nftables rules (VNF) vs Part 3's NetworkPolicy (CNF).
# For each one: 1) does it block what it should, 2) does it slow HAProxy down?
# Usage: bash firewall_test.sh     (about 15 min, after final_run.sh)
#
# The nftables rules always allow traffic inside the machine (loopback). So the client
# runs in its own network namespace, which acts like a separate machine on the network:
#   fwclient 10.20.0.2  <--veth-->  10.20.0.1 this machine (HAProxy)
source "$(dirname "$0")/common.sh"
IP=10.10.10.10; HOST_IP=10.20.0.1; OUT_IP=10.20.0.2
K="sudo k3s kubectl"
REPO=$HOME/chf-project
git -C "$REPO" pull -q --ff-only
NFT=$REPO/part2-vnf-vm/nftables/setup_nftables.sh
POLICY=$REPO/part3-cnf-k3s/cnf/networkpolicy.yaml
[ -f "$NFT" ] && [ -f "$POLICY" ] || { echo "Firewall files from Part 2 or Part 3 not found"; exit 1; }
command -v nft >/dev/null || sudo apt-get install -y -q nftables >/dev/null
rm -f results/fw_*.json results/firewall*
CHECKS=results/firewall_checks.csv
echo "setup,firewall,check,expected,result" > "$CHECKS"
client() { sudo ip netns exec fwclient sudo -u "$(id -un)" env K6_NO_USAGE_REPORT=true "$@"; }

vnf_fw() {
  sudo nft delete table inet vnf_test 2>/dev/null || true
  if [ "$1" = on ]; then sudo bash "$NFT" "$OUT_IP" >/dev/null; fi
}
cnf_fw() {
  if [ "$1" = on ]; then sed "s/BACKEND_IP/$IP/" "$POLICY" | $K apply -f - >/dev/null
  else $K delete networkpolicy haproxy --ignore-not-found >/dev/null; fi
  sleep 10   # K3s needs a moment to apply it
}
cleanup() {
  vnf_fw off
  $K delete networkpolicy haproxy --ignore-not-found >/dev/null 2>&1 || true
  sudo pkill -f 'http.server.*fwtest' || true
  sudo ip netns delete fwclient 2>/dev/null || true
  sudo ip link delete fwhost 2>/dev/null || true
  sudo systemctl start haproxy
}
trap cleanup EXIT

# The "separate machine", and small test services on both sides
sudo ip netns delete fwclient 2>/dev/null || true
sudo ip link delete fwhost 2>/dev/null || true
sudo ip netns add fwclient
sudo ip link add fwhost type veth peer name fwpeer
sudo ip link set fwpeer netns fwclient
sudo ip address add $HOST_IP/24 dev fwhost
sudo ip link set fwhost up
sudo ip -n fwclient address add $OUT_IP/24 dev fwpeer
sudo ip -n fwclient link set fwpeer up
sudo ip -n fwclient link set lo up
mkdir -p /tmp/fwtest && echo secret > /tmp/fwtest/index.html
python3 -m http.server 9999 --bind 0.0.0.0 --directory /tmp/fwtest >/dev/null 2>&1 &
for p in 8001 9999; do client python3 -m http.server $p --bind $OUT_IP --directory /tmp/fwtest >/dev/null 2>&1 & done
sleep 3
for u in "$IP:9999" "$OUT_IP:8001" "$OUT_IP:9999"; do
  curl -fs -m 3 "http://$u/" | grep -q secret || { echo "Test service $u did not start"; exit 1; }
done

check() { # setup firewall name expected command...
  local setup=$1 fw=$2 name=$3 want=$4 got=blocked; shift 4
  if "$@" >/dev/null 2>&1; then got=open; fi
  echo "$setup,$fw,$name,$want,$got" >> "$CHECKS"
  echo "  $([ $got = "$want" ] && echo OK || echo WRONG)   firewall $fw: $name is $got"
}
when_on() { if [ "$1" = on ]; then echo blocked; else echo open; fi; }
load() { # setup firewall run
  echo "[$1 firewall $2 run$3]"
  client k6 run --quiet -e TARGET_URL="$URL" -e TARGET="$1-$2" -e SCENARIO=light -e RATE=200 \
    -e RUN="$3" -e DURATION="$DURATION" -e OUT="results/fw_$1_$2_run$3.json" benchmark.js
  sleep 5
}

echo "=== VNF: nftables rules from Part 2"
sudo /usr/local/bin/k3s-killall.sh >/dev/null 2>&1 || true
sudo systemctl restart haproxy; sleep 15
URL=http://$HOST_IP:8080
for fw in off on; do
  vnf_fw $fw
  check vnf $fw "in: client to HAProxy (8080)" open client curl -fs -m 3 "$URL/health"
  check vnf $fw "in: client to test port 9999" "$(when_on $fw)" client curl -fs -m 3 "http://$HOST_IP:9999/"
  check vnf $fw "out: VM to backend port 8001" open curl -fs -m 3 "http://$OUT_IP:8001/"
  check vnf $fw "out: VM to test port 9999" "$(when_on $fw)" curl -fs -m 3 "http://$OUT_IP:9999/"
done
for run in $(seq "$RUNS"); do for fw in off on; do vnf_fw $fw; load vnf $fw "$run"; done; done
vnf_fw off

echo "=== CNF: NetworkPolicy from Part 3"
sudo systemctl stop haproxy
sudo systemctl start k3s
for _ in $(seq 60); do $K get nodes 2>/dev/null | grep -q ' Ready' && break; sleep 2; done
$K rollout status deployment/haproxy --timeout=300s
echo "Waiting 90 s for K3s to settle"; sleep 90
URL=http://$HOST_IP:30080
in_pod() { $K exec deployment/haproxy -- wget -q -T 3 -O /dev/null "$1"; }
for fw in off on; do
  cnf_fw $fw
  check cnf $fw "in: client to HAProxy (NodePort)" open client curl -fs -m 3 "$URL/health"
  check cnf $fw "out: pod to backend port 8001" open in_pod "http://$IP:8001/health"
  check cnf $fw "out: pod to test port 9999" "$(when_on $fw)" in_pod "http://$IP:9999/"
done
for run in $(seq "$RUNS"); do for fw in off on; do cnf_fw $fw; load cnf $fw "$run"; done; done

python3 - <<'P' | tee results/firewall.md
import csv, glob, json
from statistics import median
print("# Firewall test\n\n## Does it block?\n\n| Setup | Firewall | Check | Expected | Result |\n|---|---|---|---|---|")
for r in csv.DictReader(open("results/firewall_checks.csv")):
    print(f"| {r['setup'].upper()} | {r['firewall']} | {r['check']} | {r['expected']} | {r['result']}{'' if r['result'] == r['expected'] else ' **(unexpected)**'} |")
print("\n## Does it slow HAProxy down? (GET /openapi.json, 200 req/s, median (min-max))\n\n| Setup | Firewall | Runs | p95 ms | p99 ms | Errors % |\n|---|---|---|---|---|---|")
for s in ("vnf", "cnf"):
    for fw in ("off", "on"):
        d = [json.load(open(f)) for f in glob.glob(f"results/fw_{s}_{fw}_run*.json")]
        g = lambda k: [x[k] for x in d]
        c = lambda k: f"{median(g(k)):.1f} ({min(g(k)):.1f}-{max(g(k)):.1f})"
        print(f"| {s.upper()} | {fw} | {len(d)} | {c('p95_ms')} | {c('p99_ms')} | {max(g('error_pct')):.2f} |")
P
