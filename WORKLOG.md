# Project Worklog — IT.3503 (Topic A1: From VNF to CNF)

## Task & Source Ownership
- **Part 1 (`part1-backend-traffic/`):** Lorenzo Barzanti — 5G-CHF Backend, Repo & Traffic Pipeline | Sources: 3GPP TS 23.501, 3GPP TS 32.240
- **Part 2 (`part2-vnf-vm/`):** [Jonas Jahns] — VNF Architecture (Ubuntu VM + systemd + nftables) | Sources: ETSI GS NFV 002
- **Part 3 (`part3-cnf-k3s/`):** [Yicheng JIANG] — CNF Architecture (K3s + NetworkPolicy + HPA) | Sources: [K3s Quick-Start Guide](https://docs.k3s.io/quick-start), Kubernetes Docs ([Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/), [Services](https://kubernetes.io/docs/concepts/services-networking/service/), [Network Policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/), [HPA](https://kubernetes.io/docs/concepts/workloads/autoscaling/horizontal-pod-autoscale/), [EndpointSlices](https://kubernetes.io/docs/concepts/services-networking/endpoint-slices/))
- **Part 4 (`part4-benchmark-analysis/`):** [Teammate 4] — Benchmarking, Metrics & Trade-off Analysis | Sources: [IEEE Paper]

## Key Technical Decisions & Changed Assumptions
- **Architecture isolation:** Initially we considered running the database inside the tested VNF/CNF nodes, then decided to isolate the 5G-CHF backend + PostgreSQL on a shared fixed Backend VM so load tests measure strictly the HAProxy VNF vs. CNF overhead.
- **CNF deployment** — Yicheng initially assumed that CNFs had to run on bare metal. [Ericsson's 5G infrastructure guide](https://www.ericsson.com/en/blog/2020/10/guide-to-building-cloudnative-infrastructure) describes both options. [Calvillo-Fernandez et al. (IEEE Network, 2025)](https://doi.org/10.1109/MNET.2025.3552137) chose a VM for easier management despite some hypervisor overhead. We chose to run K3s in an Ubuntu VM so we could reuse our VMware setup and keep the virtualization layer common to both HAProxy deployments.
- **Measuring recovery** — How could we adapt Jonas's VNF recovery test to K3s? Jonas checked for a new HAProxy process ID. Yicheng waited until a Pod with a new UID was the Service's only ready endpoint. Both tests required `/health` to return HTTP `200` before stopping the timer.
- **Startup time** — Yicheng initially expected the CNF to start faster because containers are lightweight. Across 10 local runs per setup, median startup took 2,810 ms for the CNF and 104 ms for the VNF. Reviewing the scripts showed that we were comparing a Kubernetes rollout with a process restart on an already running VM. Neither test included VM boot time.
