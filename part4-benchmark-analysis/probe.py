"""Send a request every 20 ms on a new connection and report the outage length."""
import argparse, http.client, json, time
from urllib.parse import urlparse

p = argparse.ArgumentParser()
p.add_argument("--url", required=True)
p.add_argument("--out", required=True)
p.add_argument("--seconds", type=float, default=60)
a = p.parse_args()
u = urlparse(a.url)

log = []  # (start time, end time, ok)
t0 = time.monotonic()
while (start := time.monotonic() - t0) < a.seconds:
    try:
        c = http.client.HTTPConnection(u.hostname, u.port or 80, timeout=1)
        c.request("GET", u.path)
        ok = c.getresponse().status == 200
        c.close()
    except (OSError, http.client.HTTPException):
        ok = False
    end = time.monotonic() - t0
    log.append((start, end, ok))
    time.sleep(max(0, 0.02 - (end - start)))

bad = [i for i, x in enumerate(log) if not x[2]]
if not bad:
    result = {"downtime_s": 0.0, "failed": 0, "recovered": True}
else:
    # From the first failed request to the first success after the last failure
    recovered = bad[-1] + 1 < len(log)
    stop = log[bad[-1] + 1][1] if recovered else a.seconds
    result = {"downtime_s": round(stop - log[bad[0]][0], 3), "failed": len(bad), "recovered": recovered}
result["probes"] = len(log)
with open(a.out, "w") as f:
    json.dump(result, f, indent=2)
print(f"  downtime {result['downtime_s']} s, {result['failed']}/{len(log)} probes failed"
      + ("" if result["recovered"] else "  ** DID NOT RECOVER **"))
