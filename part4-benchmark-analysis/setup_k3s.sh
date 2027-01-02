#!/usr/bin/env bash
# Single-laptop mode: installs K3s and deploys the CNF from Part 3. Run setup_wsl.sh first.
# Usage: bash setup_k3s.sh
set -euo pipefail
cd "$(dirname "$0")"
IP=10.10.10.10
REPO=$HOME/chf-project
CNF=$REPO/part3-cnf-k3s/cnf
K="sudo k3s kubectl"
step() { echo; echo "== $*"; }

[ -f config.env ] && [ -d "$REPO" ] || { echo "Run setup_wsl.sh first"; exit 1; }
git -C "$REPO" pull -q --ff-only
[ -f "$CNF/deployment.yaml" ] || { echo "Part 3 is not in the repo"; exit 1; }
if [ "$(stat -fc %T /sys/fs/cgroup)" != cgroup2fs ]; then
  echo "K3s needs cgroup v2. In PowerShell run 'wsl --update', then 'wsl --shutdown', and try again."
  exit 1
fi

step "1/3 K3s"
if ! command -v k3s >/dev/null; then
  # Parts we do not use are switched off to save RAM. Mention this in the report.
  curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="server --disable traefik --disable servicelb --disable metrics-server --flannel-backend=host-gw" sh -
fi
sudo systemctl start k3s
for _ in $(seq 60); do $K get nodes 2>/dev/null | grep -q ' Ready' && break; sleep 2; done
$K get nodes

step "2/3 HAProxy CNF from Part 3 (1 replica, without HPA and NetworkPolicy)"
# The HPA stays off so both sides run one instance. The NetworkPolicy stays off because
# the VNF has no firewall rules active either.
$K delete hpa/haproxy-hpa networkpolicy/haproxy deployment/haproxy service/haproxy \
  configmap/haproxy-cfg --ignore-not-found
$K wait --for=delete pod -l app=haproxy --timeout=60s >/dev/null 2>&1 || true
sed "s/BACKEND_IP:/$IP:/" "$CNF/configmap.yaml" | $K apply -f -
$K apply -f - < "$CNF/deployment.yaml"
$K apply -f - < "$CNF/service.yaml"
$K rollout status deployment/haproxy --timeout=300s || {
  echo "The pod did not start. Details:"
  $K get pods -o wide; $K describe pod -l app=haproxy | tail -15; $K logs -l app=haproxy --tail=10; exit 1; }

step "3/3 Versions and check"
sed -i -E "s#^CNF_URL=[^ ]*#CNF_URL=http://$IP:30080#" config.env
mkdir -p results
{ echo "VNF: $(haproxy -v | head -1)"
  echo "CNF: $($K exec deployment/haproxy -- haproxy -v | head -1)"
  k3s --version | head -1; } | tee results/versions.txt
bash check_setup.sh cnf
