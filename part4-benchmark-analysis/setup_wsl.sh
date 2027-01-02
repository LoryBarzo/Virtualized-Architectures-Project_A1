#!/usr/bin/env bash
# Single-laptop mode: installs the backend, HAProxy (VNF) and the test tools in ONE
# Ubuntu 24.04 WSL distro. Use a separate, disposable distro. Safe to run again.
# Usage: bash setup_wsl.sh
set -euo pipefail
cd "$(dirname "$0")"
HERE=$PWD
REPO=$HOME/chf-project
IP=10.10.10.10   # fixed address, because the WSL address changes at every restart
ME=$(id -un)
step() { echo; echo "== $*"; }

[ "$(ps -p 1 -o comm=)" = systemd ] || { echo "systemd is not running in this distro"; exit 1; }
case "$HERE" in /mnt/*) echo "Copy this folder to your Linux home first (cp -r . ~/part4)"; exit 1 ;; esac

step "1/6 Packages"
sudo apt-get update -q
sudo apt-get install -y -q postgresql python3-venv python3-matplotlib haproxy curl git iproute2 >/dev/null

step "2/6 k6"
if ! command -v k6 >/dev/null; then
  curl -fsSL https://github.com/grafana/k6/releases/download/v1.3.0/k6-v1.3.0-linux-amd64.tar.gz | tar xz -C /tmp
  sudo install /tmp/k6-v1.3.0-linux-amd64/k6 /usr/local/bin/k6
fi
k6 version

step "3/6 Project code"
[ -d "$REPO" ] || git clone -q https://github.com/LoryBarzo/Virtualized-Architectures-Project_A1.git "$REPO"
git -C "$REPO" log -1 --format='using commit %h (%ad)' --date=short
[ -d "$HOME/chf-venv" ] || python3 -m venv "$HOME/chf-venv"
"$HOME/chf-venv/bin/pip" install -q -r "$REPO/part1-backend-traffic/requirements.txt"

step "4/6 Database"
sudo systemctl enable --now postgresql
until pg_isready -q -h localhost; do sleep 1; done
db() { (cd /tmp && sudo -u postgres psql -Atqc "$1"); }
[ "$(db "select 1 from pg_roles where rolname='chf_user'")" = 1 ] || db "create user chf_user password 'chf_pass'"
[ "$(db "select 1 from pg_database where datname='chf_db'")" = 1 ] || db "create database chf_db owner chf_user"

step "5/6 Backend: two CHF instances"
sudo tee /etc/systemd/system/bench-ip.service >/dev/null <<U
[Unit]
Description=Fixed address for the CHF backend
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/ip address replace $IP/32 dev lo
[Install]
WantedBy=multi-user.target
U
sudo tee /etc/systemd/system/chf@.service >/dev/null <<U
[Unit]
Description=5G CHF backend instance %i
After=postgresql.service bench-ip.service
[Service]
User=$ME
WorkingDirectory=$REPO/part1-backend-traffic
Environment=INSTANCE_ID=chf-%i
ExecStart=$HOME/chf-venv/bin/uvicorn main:app --host 0.0.0.0 --port 800%i --no-access-log
Restart=always
RestartSec=2s
[Install]
WantedBy=multi-user.target
U
sudo systemctl daemon-reload
sudo systemctl enable --now bench-ip chf@1 chf@2
for p in 8001 8002; do
  for _ in $(seq 30); do curl -fs -m 2 -o /dev/null "http://$IP:$p/health" && break; sleep 1; done
  curl -fsS -m 2 "http://$IP:$p/health"; echo
done

step "6/6 HAProxy VNF, using the scripts from Part 2"
rm -rf /tmp/vnf && cp -r "$REPO/part2-vnf-vm/vnf" /tmp/vnf
sed -i "s/BACKEND_IP:/$IP:/" /tmp/vnf/haproxy.cfg
sudo bash /tmp/vnf/setup_vnf.sh >/tmp/setup_vnf.log 2>&1 || { tail -5 /tmp/setup_vnf.log; exit 1; }
sudo systemctl restart haproxy
sleep 3

# The test scripts need sudo without a password (to kill HAProxy)
echo "$ME ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/bench >/dev/null
sudo chmod 440 /etc/sudoers.d/bench

if [ ! -f config.env ]; then
  sed -E "s#^BACKEND_IP=.*#BACKEND_IP=$IP#
          s#^VNF_URL=.*#VNF_URL=http://$IP:8080#
          s#^CNF_URL=.*#CNF_URL=http://$IP:30080   \# <- NodePort from Part 3#
          s#^(VNF_SSH|CNF_SSH)=.*#\1=#
          s#^DATABASE_URL=.*#DATABASE_URL=postgresql://chf_user:chf_pass@localhost:5432/chf_db#" \
    config.env.example > config.env
fi
echo
bash check_setup.sh vnf
