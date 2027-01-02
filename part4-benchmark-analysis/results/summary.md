# Results

Median of all runs, with (min-max) for p95 and p99.

## Load tests

| Scenario | Target req/s | Setup | Runs | p95 ms | p99 ms | Req/s | Errors % | Dropped | CPU % | RAM MB |
|---|---|---|---|---|---|---|---|---|---|---|
| cdr | 100 | VNF | 3 | 4.2 (4.2-5.4) | 5.3 (5.2-9.4) | 104.5 | 0.00 | 0 | 5.1 | 634 |
| cdr | 100 | CNF | 3 | 4.7 (4.5-4.8) | 6.5 (5.7-6.7) | 104.6 | 0.00 | 0 | 6.1 | 1124 |
| cdr | 100 | DIRECT | 3 | 4.7 (4.6-17.8) | 8.1 (6.0-72.2) | 104.4 | 0.00 | 0 | - | - |
| light | 200 | VNF | 3 | 1.5 (1.5-1.8) | 1.8 (1.8-3.7) | 208.7 | 0.00 | 0 | 5.9 | 654 |
| light | 200 | CNF | 3 | 1.6 (1.5-1.6) | 1.9 (1.9-2.0) | 208.9 | 0.00 | 0 | 7.3 | 1146 |
| light | 200 | DIRECT | 3 | 1.0 (1.0-1.1) | 1.3 (1.2-1.4) | 208.9 | 0.00 | 0 | - | - |

## Idle cost (whole VM, 30 s)

| Setup | CPU % | RAM MB |
|---|---|---|
| VNF | 0.4 | 600 |
| CNF | 1.8 | 1129 |

## Recovery (downtime seen by clients)

| Test | Runs | Median s | Min | Max |
|---|---|---|---|---|
| VNF kill -9 | 3 | 1.44 | 1.44 | 1.80 |
| CNF kill -9 | 3 | 2.85 | 1.98 | 2.94 |
