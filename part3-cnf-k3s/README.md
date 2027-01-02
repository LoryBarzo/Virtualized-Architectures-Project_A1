# Part 3 — HAProxy CNF on an Ubuntu VM

This part deploys HAProxy as a cloud-native network function (CNF) on an Ubuntu VM running K3s. HAProxy listens on port `8080` and balances requests between two CHF backend instances. A NodePort Service exposes HAProxy on port `30080`.

We tested this setup on Ubuntu Server 24.04 LTS in VMware Workstation with 2 vCPUs, 4 GB of RAM and a 20 GB disk. The single node ran K3s `v1.37.4+k3s1` with the `haproxy:3.2.31-alpine` image. Both CHF instances and PostgreSQL ran on a separate VM.

## Prerequisites

- An Ubuntu VM named `cnf-k3s` using `systemd`, with this repository available on the VM.
- The CHF backend running and reachable from the VM on ports `8001` and `8002`. Its `/health` endpoint must return HTTP `200`.
- `curl` and Python 3 installed on the VM.

  ```bash
  sudo apt-get update
  sudo apt-get install -y curl python3
  ```

If K3s is not installed, use the [K3s installation script](https://docs.k3s.io/quick-start) to set up a single-node cluster.

```bash
curl -sfL https://get.k3s.io | sh -
```

Run `sudo k3s kubectl get nodes` and wait until `cnf-k3s` is the only node and its status is `Ready`.

## Find and verify the backend IP

On the backend VM, find its IP address.

```bash
hostname -I
```

Choose the IPv4 address on the network that the CNF VM can reach. On the CNF VM, replace the example address with the backend VM's IP and verify that both instances respond.

```bash
BACKEND_IP=192.168.1.50
curl -i "http://${BACKEND_IP}:8001/health"
curl -i "http://${BACKEND_IP}:8002/health"
```

Both requests should return HTTP `200`. If they fail, check that the backend instances are running and that the backend VM's firewall allows traffic on ports `8001` and `8002`.

## Configure and install HAProxy

Replace `BACKEND_IP` in [`cnf/configmap.yaml`](cnf/configmap.yaml) and [`cnf/networkpolicy.yaml`](cnf/networkpolicy.yaml) with the IP address verified above. Use the same address for both backend instances and keep the `/32` suffix in the NetworkPolicy.

From the repository root, deploy HAProxy in the `default` namespace.

```bash
cd part3-cnf-k3s/cnf
sudo k3s kubectl -n default apply -f configmap.yaml -f networkpolicy.yaml
sudo k3s kubectl -n default apply -f deployment.yaml -f service.yaml -f hpa.yaml
sudo k3s kubectl -n default rollout status deployment/haproxy
```

The [Deployment](cnf/deployment.yaml) starts HAProxy with the configuration from the ConfigMap. The NetworkPolicy allows incoming traffic on TCP port `8080` and limits outgoing traffic to the two CHF ports on the backend VM. The [Horizontal Pod Autoscaler](cnf/hpa.yaml) scales HAProxy from 1 to 4 replicas with a target average CPU utilization of 70% of the requested CPU.

Check that the [Service](cnf/service.yaml) is running and the health endpoint responds.

```bash
sudo k3s kubectl -n default get deployment/haproxy service/haproxy hpa/haproxy-hpa
NODE_IP=$(sudo k3s kubectl get node cnf-k3s -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
curl -i "http://${NODE_IP}:30080/health"
```

If the health check fails, verify that the Pod is ready and that the backend IP matches in both YAML files.

### Change the backend IP

When switching to the shared backend VM, [verify the new IP](#find-and-verify-the-backend-ip) first. Replace the old IP in both server entries in `configmap.yaml` and in the `/32` rule in `networkpolicy.yaml`.

From the `cnf` directory, reapply both files and restart the Deployment. HAProxy mounts its configuration using `subPath`, so running Pods only pick up the change when replaced. Traffic may be interrupted during the switch.

```bash
sudo k3s kubectl -n default apply -f configmap.yaml -f networkpolicy.yaml
sudo k3s kubectl -n default rollout restart deployment/haproxy
sudo k3s kubectl -n default rollout status deployment/haproxy
NODE_IP=$(sudo k3s kubectl get node cnf-k3s -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
curl -i "http://${NODE_IP}:30080/health"
```

### Verify autoscaling

On the CNF VM, check that CPU metrics are available and watch the HPA. Leave this terminal open during the test.

```bash
sudo k3s kubectl -n default top pods -l app=haproxy
sudo k3s kubectl -n default get hpa haproxy-hpa -w
```

On a separate Ubuntu VM with `wrk` installed, replace the example address with the CNF node's IP. Run this sample load only against the lab Service.

```bash
NODE_IP=192.168.1.51
wrk -t2 -c50 -d90s "http://${NODE_IP}:30080/health"
```

Watch the `TARGETS` and `REPLICAS` columns after the load stops. In our local test, HAProxy scaled from 1 to 3 Pods and returned to 1. The replica count depends on CPU usage. The HPA uses a 60-second stabilization window, so scale-down can take longer than a minute. Press `Ctrl+C` to stop watching, then repeat the NodePort health check.

## Measure startup and Pod recovery

Stop any load tests and wait until HAProxy has one ready replica. From the `cnf` directory, run the [measurement script](cnf/measure_cnf.sh) with `--check` to verify the setup without changing the Deployment.

```bash
sudo bash measure_cnf.sh --check
```

Once the script prints `Preflight OK`, start the benchmark. This briefly interrupts traffic, so run it only in a test environment.

```bash
sudo bash measure_cnf.sh --run
```

The script performs 10 runs. Each run restarts the Deployment to measure startup, then deletes the HAProxy Pod and measures automatic recovery. For both measurements, the script waits until a Pod with a new UID is the only ready Service endpoint and `/health` returns HTTP `200` through the NodePort.

The script writes the results to [`cnf/results/cnf_results.csv`](cnf/results/cnf_results.csv), with times in milliseconds.

| Column | Meaning |
| --- | --- |
| `run` | Run number |
| `startup_ms` | Time from the rollout restart request until the new Pod serves the health check |
| `recovery_ms` | Time from the Pod deletion request until the replacement Pod serves the health check |

When a new benchmark starts, the script saves the previous CSV under a timestamped name in the same directory.
