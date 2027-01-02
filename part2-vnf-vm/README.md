# Part 2 — HAProxy VNF on an Ubuntu VM

This part deploys HAProxy as a virtual network function (VNF) on an Ubuntu VM. HAProxy listens on port `8080`, balances requests between two CHF backend instances, and is managed by `systemd` so it restarts after a crash.

## Prerequisites

- An Ubuntu VM using `systemd`, with this repository available on the VM.
- The CHF backend running and reachable from the VM on ports `8001` and `8002`; its `/health` endpoint must return HTTP `200`.
- `curl` installed on the VM:

  ```bash
  sudo apt-get update
  sudo apt-get install -y curl
  ```

## Find and verify the backend IP

On the backend VM, find its IP address:

```bash
hostname -I
```

Choose the address on the network that the VNF VM can reach (not `127.0.0.1`). On the VNF VM, verify that both backend instances respond before configuring HAProxy. Replace the example address with the backend VM's IP:

```bash
BACKEND_IP=192.168.1.50
curl -i "http://${BACKEND_IP}:8001/health"
curl -i "http://${BACKEND_IP}:8002/health"
```

Both requests should return HTTP `200`. If they fail, check that the backend instances are running and that the backend VM's firewall allows traffic on ports `8001` and `8002`.

## Configure and install HAProxy

From the repository root, edit [`vnf/haproxy.cfg`](vnf/haproxy.cfg) and replace `BACKEND_IP` with the IP address verified above. The same address is used for both backend instances.

Then install and start HAProxy:

```bash
cd part2-vnf-vm/vnf
sudo bash setup_vnf.sh
```

The setup script installs HAProxy, validates and installs the configuration, enables the service at startup, and configures automatic restarts after a crash.

Check that the service is running and the health endpoint responds:

```bash
sudo systemctl status haproxy --no-pager
curl -i http://localhost:8080/health
```

The health check can fail if the backend is unavailable, the address in `haproxy.cfg` is incorrect, or the backend VM's firewall blocks ports `8001` or `8002`.

## Test the nftables firewall

The nftables script applies temporary rules on the VNF VM. It allows inbound SSH (port `22` by default) and HAProxy (`8080`), and outbound connections to the backend IP on ports `8001` and `8002`. Other new inbound and outbound connections are blocked. The rules are removed on reboot.

From the repository root, run the script with the same backend IP used in `haproxy.cfg`:

```bash
cd part2-vnf-vm/nftables
sudo bash setup_nftables.sh 192.168.1.50
```

Replace `192.168.1.50` with the reachable backend IP. To use a non-default SSH port, pass it as a second argument. If nftables is not installed, install it with `sudo apt install nftables`.

Check UFW before running the script:

```bash
sudo ufw status
```

If it reports `Status: active`, disable UFW only if this VM should use the nftables test rules. Prefer doing this from the VM console; do not risk losing remote SSH access. Then confirm it is inactive:

```bash
sudo ufw disable
sudo ufw status
```

The script refuses to run while UFW is active and does not disable it automatically.

Check that the rules are loaded and both the backends and HAProxy still respond:

```bash
sudo nft list table inet vnf_test
curl -i http://192.168.1.50:8001/health
curl -i http://192.168.1.50:8002/health
curl -i http://localhost:8080/health
```

Replace the example IP in both backend checks. To remove the temporary rules before rebooting:

```bash
sudo nft delete table inet vnf_test
```

## Measure startup and crash recovery

Run the benchmark from the `vnf` directory:

```bash
sudo bash measure_vnf.sh
```

The script performs 10 runs. Each run restarts HAProxy to measure startup, then sends `SIGKILL` to its main process and measures the automatic recovery. This briefly interrupts traffic; run the benchmark only in a test environment.

Results are written to [`vnf/results/vnf_results.csv`](vnf/results/vnf_results.csv), with times in milliseconds:

| Column | Meaning |
| --- | --- |
| `run` | Run number |
| `startup_ms` | Time from the HAProxy restart request until `/health` returns HTTP `200` |
| `recovery_ms` | Time from killing the HAProxy process until a new process is running and `/health` returns HTTP `200` |

The CSV is overwritten when a new benchmark starts.
