# Firewall test

## Does it block?

| Setup | Firewall | Check | Expected | Result |
|---|---|---|---|---|
| VNF | off | in: client to HAProxy (8080) | open | open |
| VNF | off | in: client to test port 9999 | open | open |
| VNF | off | out: VM to backend port 8001 | open | open |
| VNF | off | out: VM to test port 9999 | open | open |
| VNF | on | in: client to HAProxy (8080) | open | open |
| VNF | on | in: client to test port 9999 | blocked | blocked |
| VNF | on | out: VM to backend port 8001 | open | open |
| VNF | on | out: VM to test port 9999 | blocked | blocked |
| CNF | off | in: client to HAProxy (NodePort) | open | open |
| CNF | off | out: pod to backend port 8001 | open | open |
| CNF | off | out: pod to test port 9999 | open | open |
| CNF | on | in: client to HAProxy (NodePort) | open | open |
| CNF | on | out: pod to backend port 8001 | open | open |
| CNF | on | out: pod to test port 9999 | blocked | blocked |

## Does it slow HAProxy down? (GET /openapi.json, 200 req/s, median (min-max))

| Setup | Firewall | Runs | p95 ms | p99 ms | Errors % |
|---|---|---|---|---|---|
| VNF | off | 3 | 2.0 (1.4-2.8) | 3.0 (1.8-5.4) | 0.00 |
| VNF | on | 3 | 2.0 (1.4-3.0) | 2.8 (1.8-4.4) | 0.00 |
| CNF | off | 3 | 1.6 (1.5-1.6) | 2.1 (2.0-2.1) | 0.00 |
| CNF | on | 3 | 1.4 (1.4-1.7) | 2.1 (2.1-2.2) | 0.00 |
