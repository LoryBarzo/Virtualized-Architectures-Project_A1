# Part 4 — Benchmarking & Comparative Analysis

Compares the HAProxy VNF (Ubuntu VM + systemd) with the CNF (K3s) under the same load.

## Quick start
Run everything on the computer that hosts the VMs, **not inside a VM**. On Windows, use WSL.
Keep all the files together in this folder.

> The tests empty the `cdrs` table and kill HAProxy a few times on purpose.

## 1. Setup
**Install the tools** (Ubuntu or WSL):
```bash
sudo apt update && sudo apt install -y postgresql-client python3-matplotlib curl openssh-client
curl -L https://github.com/grafana/k6/releases/download/v1.3.0/k6-v1.3.0-linux-amd64.tar.gz | tar xz
sudo mv k6-v1.3.0-linux-amd64/k6 /usr/local/bin/
```
On a Mac: `brew install k6 libpq`, add `libpq` to your PATH, then `pip3 install matplotlib`.

**Fill in the settings:**
```bash
cp config.env.example config.env
nano config.env
```
| Setting | When | Value |
|---|---|---|
| `BACKEND_IP` | Day 1 | IP of the backend VM |
| `VNF_URL` | Day 1 | `http://<VNF VM IP>:8080` |
| `VNF_SSH` | Day 1 | `<user>@<VNF VM IP>` |
| `CNF_URL` | Day 2 | `http://<CNF VM IP>:<NodePort>` |
| `CNF_SSH` | Day 2 | `<user>@<CNF VM IP>` |
| `K8S_DEPLOY`, `K8S_NAMESPACE` | Day 2 | Names used in Part 3 |

Leave the load levels as they are. Do not commit `config.env`.

### Alternative: everything on one laptop (WSL, 8 GB RAM)
`bash setup_wsl.sh` installs the backend, HAProxy (with the Part 2 scripts) and the test tools
in one Ubuntu 24.04 WSL distro, and writes `config.env`. Use a separate, disposable distro.
VNF and CNF are then tested one after the other in that same VM.

Then `bash setup_k3s.sh` installs K3s and deploys the Part 3 files (one replica), and
`bash final_run.sh` measures baseline, VNF and CNF in one session (about 25 min).
K3s runs without Traefik, ServiceLB and metrics-server to save RAM. The Part 3 HPA and
NetworkPolicy are not applied in the main comparison, so both sides run one plain instance.
HAProxy versions differ (Ubuntu package vs container image), see `results/versions.txt`.

`bash firewall_test.sh` (about 15 min) tests the security side separately: the Part 2 nftables
rules against the Part 3 NetworkPolicy. It checks what each one blocks and measures latency with
the firewall off and on. The client runs in its own network namespace, like a separate machine,
because the nftables rules always allow loopback traffic. Results: `results/firewall.md`.

**Limitation to report:** k6, the backend and the proxy share the same CPU, so CPU and RAM
figures include all of them. Only the difference between VNF and CNF is meaningful.

## 2. Before measuring
- [ ] Same vCPU, RAM and Ubuntu version on the VNF and CNF VMs
- [ ] If all VMs share one laptop: only the VM under test + the backend VM are on
- [ ] CNF: HPA removed and exactly 1 replica
- [ ] Firewall / NetworkPolicy active on both sides (or off on both)
- [ ] The load machine can reach PostgreSQL (port 5432) on the backend VM
- [ ] Nothing changes between day 1 and day 2: same backend code, VM sizes and `config.env`

## 3. Run
```bash
bash check_setup.sh vnf      # fix anything marked FAIL first
bash day1_vnf.sh             # baseline + VNF load + VNF recovery, about 15 min

bash check_setup.sh cnf      # once K3s is running
bash day2_cnf.sh             # CNF load + CNF recovery + charts, about 10 min
```
Results go to `results/summary.md`, `results/summary.csv` and `charts/`.

Optional extras: `bash recovery_test.sh cnf-delete` (pod deletion) and, with the HPA
enabled, `bash hpa_test.sh 400`. Then run `python3 analyze.py` again.

**After each day:** keep the `results/` folder (day 2 needs the day 1 files) and send a copy to the Part 4 owner.

## If `check_setup.sh` shows FAIL
| FAIL line | Fix |
|---|---|
| SSH login without password | `ssh-copy-id <user>@<VM IP>` (run `ssh-keygen` first if you have no key) |
| sudo without password | On the VM: `echo "$USER ALL=(ALL) NOPASSWD:ALL" \| sudo tee /etc/sudoers.d/bench`. Delete that file after the project |
| backend answers | Start both FastAPI instances with `--host 0.0.0.0` and check the VM's firewall |
| database reachable | PostgreSQL must be reachable on port 5432 from this computer |
| HAProxy answers | On the VNF VM: `sudo systemctl restart haproxy`, then check the backend IP in its config |

## What is measured
| Test | How | Why |
|---|---|---|
| `cdr` | `POST /cdr` at a fixed rate | Realistic 5G charging traffic, includes the database |
| `light` | `GET /openapi.json` at a fixed rate | No database, so the proxy's own cost is visible |
| `direct` | Same load without HAProxy | Setup latency minus `direct` = overhead of that setup |
| Recovery | New connection every 20 ms while HAProxy is killed | Downtime as a client sees it |
| CPU / RAM | Whole VM, every second | Includes the K3s control plane, which is part of the CNF's cost |

`/health` is not used as the light test because it queries PostgreSQL. `/stats` is left out
because it scans the whole table and gets slower as CDRs accumulate. The table is emptied
before every run for the same reason.

Startup times come from Parts 2 and 3.
