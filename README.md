# IT.3503 — Project A1. From VNF to CNF: 5G Charging Function (CHF) Proxy Benchmark

## Repository Structure
- `part1-backend-traffic/` — FastAPI 5G-CHF backend (ports `8001`, `8002`), PostgreSQL schema, Python CDR generator, and `k6` load test scripts.
- `part2-vnf-vm/` — Ubuntu VM setup, `systemd` service, and `nftables` firewall rules for HAProxy VNF.
- `part3-cnf-k3s/` — K3s manifests (Deployment, ConfigMap, NodePort Service, `NetworkPolicy`, HPA) for HAProxy CNF.
- `part4-benchmark-analysis/` — Benchmark raw outputs, comparison charts, and architecture diagrams.
- `docs/` — Final report (3-4 pages, IEEE format) and 5-slide presentation.

## Backend API Contract (Part 1)
- `POST /cdr` — Ingests a 5G Charging Data Record (Voice, SMS, Data) into PostgreSQL.
- `GET /stats` — Returns aggregated CDR statistics and the `INSTANCE_ID` serving the request.
- `GET /health` — Health check endpoint used by HAProxy (`200 OK`).
