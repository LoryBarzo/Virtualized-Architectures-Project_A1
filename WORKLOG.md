# Project Worklog — IT.3503 (Topic A1: From VNF to CNF)

## Task & Source Ownership
- **Part 1 (`part1-backend-traffic/`):** Lorenzo Barzanti — 5G-CHF Backend, Repo & Traffic Pipeline | Sources: 3GPP TS 23.501, 3GPP TS 32.240
- **Part 2 (`part2-vnf-vm/`):** [Jonas Jahns] — VNF Architecture (Ubuntu VM + systemd + nftables) | Sources: ETSI GS NFV 002
- **Part 3 (`part3-cnf-k3s/`):** [Teammate 3] — CNF Architecture (K3s + NetworkPolicy + HPA) | Sources: Kubernetes Docs / CNCF
- **Part 4 (`part4-benchmark-analysis/`):** [Teammate 4] — Benchmarking, Metrics & Trade-off Analysis | Sources: [IEEE Paper]

## Key Technical Decisions & Changed Assumptions
- **Architecture isolation:** Initially we considered running the database inside the tested VNF/CNF nodes, then decided to isolate the 5G-CHF backend + PostgreSQL on a shared fixed Backend VM so load tests measure strictly the HAProxy VNF vs. CNF overhead.
