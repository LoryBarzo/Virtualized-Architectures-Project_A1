#!/usr/bin/env bash
set -euo pipefail

# Install and configure HAProxy on Ubuntu.
if [[ $EUID -ne 0 ]]; then
    echo "Run this script with sudo."
    exit 1
fi

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

apt-get update
apt-get install -y haproxy

install -m 0644 "$SCRIPT_DIR/haproxy.cfg" /etc/haproxy/haproxy.cfg

# Validate the configuration before starting the service.
haproxy -c -f /etc/haproxy/haproxy.cfg

# Keep HAProxy restarted by systemd after crashes.
mkdir -p /etc/systemd/system/haproxy.service.d
cat > /etc/systemd/system/haproxy.service.d/override.conf <<'EOF'
[Service]
Restart=always
RestartSec=1s
EOF

systemctl daemon-reload
systemctl enable --now haproxy

echo "HAProxy is installed and running on port 8080."
