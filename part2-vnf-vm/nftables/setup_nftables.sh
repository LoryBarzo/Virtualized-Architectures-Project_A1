#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run with sudo." >&2
    exit 1
fi
if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "Usage: sudo $0 <BACKEND_IP> [SSH_PORT]" >&2
    exit 1
fi

BACKEND_IP=$1
SSH_PORT=${2:-22}

if ! command -v nft >/dev/null 2>&1; then
    echo "nftables is not installed. After apt is available, run: sudo apt install nftables" >&2
    exit 1
fi
if ! python3 -c 'import ipaddress, sys; ipaddress.IPv4Address(sys.argv[1])' "$BACKEND_IP"; then
    echo "Enter a valid backend IPv4 address." >&2
    exit 1
fi
if [[ ! "$SSH_PORT" =~ ^[0-9]+$ ]] || (( SSH_PORT < 1 || SSH_PORT > 65535 )); then
    echo "SSH port must be between 1 and 65535." >&2
    exit 1
fi
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q '^Status: active'; then
    echo "UFW is active. Disable it before running this test." >&2
    exit 1
fi
if nft list table inet vnf_test >/dev/null 2>&1; then
    echo "The test table already exists. Remove it with: sudo nft delete table inet vnf_test" >&2
    exit 1
fi

RULES=$(mktemp)
trap 'rm -f "$RULES"' EXIT
cat > "$RULES" <<EOF
table inet vnf_test {
    chain input {
        type filter hook input priority -10; policy drop;
        ct state established,related accept
        iifname "lo" accept
        tcp dport $SSH_PORT accept
        tcp dport 8080 accept
        udp sport 67 udp dport 68 accept
        udp sport 547 udp dport 546 accept
    }
    chain output {
        type filter hook output priority -10; policy drop;
        ct state established,related accept
        oifname "lo" accept
        ip daddr $BACKEND_IP tcp dport { 8001, 8002 } accept
        udp sport 68 udp dport 67 accept
        udp sport 546 udp dport 547 accept
    }
}
EOF

nft -f "$RULES"
echo "Temporary rules applied. SSH/$SSH_PORT, port 8080, and backend $BACKEND_IP:8001/8002 are allowed."
echo "Remove the test rules with: sudo nft delete table inet vnf_test"
