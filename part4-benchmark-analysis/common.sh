# Shared helpers. Sourced by the other scripts.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
[ -f config.env ] || { echo "Missing config.env: cp config.env.example config.env and edit it"; exit 1; }
source ./config.env
export K6_NO_USAGE_REPORT=true
mkdir -p results

set_target() {
  TARGET="${1:-}"
  case "$TARGET" in
    vnf)    URL=$VNF_URL;    HOST=$VNF_SSH ;;
    cnf)    URL=$CNF_URL;    HOST=$CNF_SSH ;;
    direct) URL=$DIRECT_URL; HOST=none ;;
    *) echo "Unknown target '$TARGET' (use vnf, cnf or direct)"; exit 1 ;;
  esac
}

# Run a command on a VM (or locally if the SSH setting is empty)
on_vm() {
  if [ -z "$HOST" ]; then bash -c "$1"; else ssh -o BatchMode=yes "$HOST" "$1"; fi
}

check_up() {
  curl -fsS -m 5 "$URL/health" >/dev/null || { echo "$TARGET is not answering at $URL/health"; exit 1; }
}

reset_db() { psql "$DATABASE_URL" -qc 'TRUNCATE cdrs' ; }

# Whole-VM CPU % and used RAM (MB), once per second for $1 seconds, as CSV.
# Whole VM on purpose: the K3s control plane is part of the cost of the CNF.
SAMPLER='
read_cpu() { awk "/^cpu /{print \$2+\$3+\$4+\$7+\$8+\$9, \$2+\$3+\$4+\$5+\$6+\$7+\$8+\$9}" /proc/stat; }
echo cpu_pct,ram_mb
set -- $(read_cpu); b=$1; t=$2
i=0; while [ $i -lt SECONDS_ ]; do
  sleep 1; set -- $(read_cpu)
  c=$(awk -v b=$(($1-b)) -v t=$(($2-t)) "BEGIN{printf \"%.1f\", t?100*b/t:0}"); b=$1; t=$2
  m=$(awk "/MemTotal/{a=\$2}/MemAvailable/{v=\$2}END{printf \"%.0f\",(a-v)/1024}" /proc/meminfo)
  echo "$c,$m"; i=$((i+1))
done'
sample() { on_vm "${SAMPLER/SECONDS_/$1}"; }
