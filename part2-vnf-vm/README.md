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

## Configure and install HAProxy

From the repository root, edit [`vnf/haproxy.cfg`](vnf/haproxy.cfg) and replace `BACKEND_IP` with the backend VM's IP address. The same address is used for both backend instances.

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
```
