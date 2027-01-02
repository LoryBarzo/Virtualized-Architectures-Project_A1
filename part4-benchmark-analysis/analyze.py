"""Turn results/ into summary tables and charts/. Usage: python3 analyze.py"""
import csv, glob, json, os, re
from collections import defaultdict
from statistics import mean, median

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import MaxNLocator

os.chdir(os.path.dirname(os.path.abspath(__file__)))
os.makedirs("charts", exist_ok=True)
COLOR = {"vnf": "#257de0", "cnf": "#f47230", "direct": "#8a8a8a"}
LABEL = {"vnf": "VNF (VM + systemd)", "cnf": "CNF (K3s)", "direct": "No proxy"}
MARK = {"vnf": "o", "cnf": "s", "direct": "^"}
TITLE = {"cdr": "POST /cdr (with database)", "light": "GET /openapi.json (no database)"}
plt.rcParams.update({
    "font.size": 11, "axes.spines.top": False, "axes.spines.right": False,
    "axes.edgecolor": "#b5b5b5", "axes.grid": True, "axes.grid.axis": "y",
    "grid.color": "#e6e6e6", "axes.axisbelow": True, "text.color": "#222222",
    "axes.titlesize": 12, "axes.titleweight": "bold", "axes.titlelocation": "left"})


def save(fig, name):
    fig.savefig(f"charts/{name}.png", dpi=200, bbox_inches="tight", facecolor="white")
    plt.close(fig)
    print(f"  charts/{name}.png")


def resources(path):
    if not os.path.exists(path):
        return None
    rows = list(csv.DictReader(open(path)))
    return (mean(float(r["cpu_pct"]) for r in rows), mean(float(r["ram_mb"]) for r in rows)) if rows else None


# ---------- load tests ----------
groups = defaultdict(list)
for path in glob.glob("results/load_*.json"):
    d = json.load(open(path))
    res = resources(path.replace("load_", "res_").replace(".json", ".csv"))
    d["cpu_pct"], d["ram_mb"] = res if res else (None, None)
    groups[(d["scenario"], d["rate"], d["target"])].append(d)

METRICS = ["med_ms", "p95_ms", "p99_ms", "throughput_rps", "error_pct", "dropped", "cpu_pct", "ram_mb"]
summary = {}
for key, runs in groups.items():
    summary[key] = {}
    for m in METRICS:
        vals = [r[m] for r in runs if r[m] is not None]
        summary[key][m] = (median(vals), min(vals), max(vals)) if vals else None
targets = [t for t in COLOR if any(k[2] == t for k in summary)]
md = ["# Results", "", "Median of all runs, with (min-max) for p95 and p99.", ""]

if summary:
    head = ["Scenario", "Target req/s", "Setup", "Runs", "p95 ms", "p99 ms", "Req/s", "Errors %", "Dropped", "CPU %", "RAM MB"]
    md += ["## Load tests", "", "| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    order = sorted(summary, key=lambda k: (k[0], k[1], list(COLOR).index(k[2])))
    with open("results/summary.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["scenario", "rate", "target", "runs"] + METRICS)
        for k in order:
            s = summary[k]
            w.writerow([*k, len(groups[k])] + [round(s[m][0], 2) if s[m] else "" for m in METRICS])
            one = lambda m, n=1: f"{s[m][0]:.{n}f}" if s[m] else "-"
            rng = lambda m: f"{s[m][0]:.1f} ({s[m][1]:.1f}-{s[m][2]:.1f})"
            md.append("| " + " | ".join([k[0], str(k[1]), k[2].upper(), str(len(groups[k])), rng("p95_ms"), rng("p99_ms"),
                      one("throughput_rps"), one("error_pct", 2), one("dropped", 0), one("cpu_pct"), one("ram_mb", 0)]) + " |")

    def bars(ax, scenario, metric):
        """Used when only one load level was tested."""
        pts = [(k[2], summary[k][metric]) for k in order if k[0] == scenario and summary[k][metric]]
        top = max(p[1][2] for p in pts) or 1
        for i, (t, (mid, lo, hi)) in enumerate(pts):
            ax.bar(i, mid, width=0.5, color=COLOR[t], label=LABEL[t])
            ax.errorbar(i, mid, yerr=[[mid - lo], [hi - mid]], color="#222222", capsize=4, elinewidth=1)
            ax.text(i, hi + top * 0.04, f"{mid:.1f}" if top < 100 else f"{mid:.0f}", ha="center")
        ax.set_xticks(range(len(pts)), [LABEL[p[0]] for p in pts])
        ax.set_xlim(-0.6, len(pts) - 0.4)
        ax.set_ylim(0, top * 1.18)
        ax.set_xlabel(f"at {[k[1] for k in order if k[0] == scenario][0]} requests/s")

    def lines(ax, scenario, metric):
        if len({k[1] for k in order if k[0] == scenario}) == 1:
            return bars(ax, scenario, metric)
        for t in targets:
            pts = [(k[1], summary[k][metric]) for k in order if k[0] == scenario and k[2] == t and summary[k][metric]]
            if pts:
                x = [p[0] for p in pts]
                y = [p[1][0] for p in pts]
                err = [[p[1][0] - p[1][1] for p in pts], [p[1][2] - p[1][0] for p in pts]]
                ax.errorbar(x, y, yerr=err, color=COLOR[t], marker=MARK[t], ms=7, lw=2, capsize=3, elinewidth=1, label=LABEL[t])
        ax.set_xticks(sorted({k[1] for k in order if k[0] == scenario}))
        ax.set_ylim(bottom=0)
        ax.set_xlabel("Load (requests/s)")

    scenarios = [s for s in TITLE if any(k[0] == s for k in summary)]
    for name, metrics, unit in [("latency", [("p95_ms", "p95"), ("p99_ms", "p99")], "Latency (ms)"),
                                ("resources", [("cpu_pct", "CPU of the whole VM (%)"), ("ram_mb", "RAM of the whole VM (MB)")], None)]:
        if name == "resources" and not any(summary[k]["cpu_pct"] for k in summary):
            continue
        fig, axes = plt.subplots(len(scenarios), 2, figsize=(10, 3.6 * len(scenarios)), squeeze=False)
        for i, s in enumerate(scenarios):
            for j, (m, lab) in enumerate(metrics):
                lines(axes[i][j], s, m)
                axes[i][j].set_title(f"{lab}: {TITLE[s]}" if unit else TITLE[s])
                axes[i][j].set_ylabel(unit or lab)
        single = all(len({k[1] for k in order if k[0] == s}) == 1 for s in scenarios)
        h, l = axes[0][0].get_legend_handles_labels()
        keep = [n for n, x in enumerate(l) if unit or x != LABEL["direct"]]
        fig.tight_layout()
        if not single:  # bars are already named on the axis
            fig.legend([h[n] for n in keep], [l[n] for n in keep], loc="lower center", bbox_to_anchor=(0.5, 1.0), ncol=3, frameon=False)
        save(fig, name)

    for k in order:
        s = summary[k]
        if s["error_pct"][0] > 1 or s["dropped"][0] > 0:
            print(f"  WARNING {k}: errors {s['error_pct'][0]:.1f}%, dropped {s['dropped'][0]:.0f}. This level is past saturation.")

idle = {t: resources(f"results/idle_{t}.csv") for t in ("vnf", "cnf")}
if any(idle.values()):
    md += ["", "## Idle cost (whole VM, 30 s)", "", "| Setup | CPU % | RAM MB |", "|---|---|---|"]
    md += [f"| {t.upper()} | {v[0]:.1f} | {v[1]:.0f} |" for t, v in idle.items() if v]

# ---------- recovery ----------
rec, stuck = defaultdict(list), []
for path in sorted(glob.glob("results/recovery_*.json")):
    d = json.load(open(path))
    mode = re.match(r"recovery_(.+)_run", os.path.basename(path)).group(1)
    if d["recovered"] and d["failed"]:
        rec[mode].append(d["downtime_s"])
    else:
        stuck.append(path)
if stuck:
    print("  WARNING excluded, no outage seen or never recovered:", ", ".join(stuck))
if rec:
    names = {"vnf": "VNF\nkill -9", "cnf": "CNF\nkill -9", "cnf-delete": "CNF\npod deleted"}
    modes = [m for m in names if m in rec]
    md += ["", "## Recovery (downtime seen by clients)", "", "| Test | Runs | Median s | Min | Max |", "|---|---|---|---|---|"]
    md += [f"| {names[m].replace(chr(10), ' ')} | {len(rec[m])} | {median(rec[m]):.2f} | {min(rec[m]):.2f} | {max(rec[m]):.2f} |" for m in modes]
    fig, ax = plt.subplots(figsize=(5.5, 3.6))
    med = [median(rec[m]) for m in modes]
    ax.bar(range(len(modes)), med, width=0.5, color=[COLOR[m[:3]] for m in modes])
    top = max(max(v) for v in rec.values())
    for i, m in enumerate(modes):
        ax.plot([i] * len(rec[m]), rec[m], "o", color="#222222", ms=4)
        ax.text(i, max(rec[m]) + top * 0.04, f"{med[i]:.2f} s", ha="center")
    ax.set_xticks(range(len(modes)), [names[m] for m in modes])
    ax.set_xlim(-0.6, len(modes) - 0.4)
    ax.set_ylim(0, top * 1.18)
    ax.set_ylabel("Downtime (s)")
    ax.set_title("Recovery after a crash (bar = median, dots = runs)")
    save(fig, "recovery")

# ---------- HPA ----------
if os.path.exists("results/hpa_requests.csv"):
    start = int(open("results/hpa_start.txt").read())
    bins = defaultdict(list)
    for r in csv.DictReader(open("results/hpa_requests.csv")):
        if r["metric_name"] == "http_req_duration":
            bins[(int(r["timestamp"]) - start) // 5 * 5].append(float(r["metric_value"]))
    x = sorted(bins)[:-1]
    reps = [(int(r["second"]), int(r["replicas"])) for r in csv.DictReader(open("results/hpa_replicas.csv"))]
    p95 = [sorted(bins[b])[int(0.95 * (len(bins[b]) - 1))] for b in x]
    fig, ax = plt.subplots(3, 1, figsize=(8, 6.5), sharex=True)
    ax[0].plot(x, [len(bins[b]) / 5 for b in x], color=COLOR["cnf"], lw=2)
    ax[0].set_title("Load (requests/s)")
    ax[1].step([r[0] for r in reps], [r[1] for r in reps], where="post", color=COLOR["cnf"], lw=2)
    ax[1].set_title("Ready HAProxy pods")
    ax[1].yaxis.set_major_locator(MaxNLocator(integer=True))
    ax[2].plot(x, p95, color=COLOR["cnf"], lw=2)
    ax[2].set_title("p95 latency (ms)")
    ax[2].set_xlabel("Time (s)")
    for a in ax:
        a.set_ylim(bottom=0)
    fig.tight_layout()
    save(fig, "hpa")
    first = next((t for t, n in reps if n > reps[0][1]), None)
    md += ["", "## Autoscaling", "", f"Pods: {reps[0][1]} at start, {max(n for _, n in reps)} at peak. " +
           (f"First extra pod ready at {first} s." if first else "**The HPA never scaled up.**")]

with open("results/summary.md", "w") as f:
    f.write("\n".join(md) + "\n")
print("  results/summary.md")
