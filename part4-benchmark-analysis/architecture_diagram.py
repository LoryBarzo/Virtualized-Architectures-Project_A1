"""Draws charts/architecture.png and .svg. Edit the text here if the setup changes."""
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

os.chdir(os.path.dirname(os.path.abspath(__file__)))
os.makedirs("charts", exist_ok=True)
fig, ax = plt.subplots(figsize=(12, 6.2))
ax.set_xlim(0, 120); ax.set_ylim(0, 62); ax.axis("off")
BLUE, ORANGE, GREY, INK = "#257de0", "#f47230", "#6b6b6b", "#222222"


def box(x, y, w, h, text="", edge=GREY, fill="white", size=10, bold=False, title=None):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0,rounding_size=1.2", fc=fill, ec=edge, lw=1.6))
    if title:
        ax.text(x + 1.5, y + h - 1.6, title, va="top", fontsize=11, weight="bold", color=INK)
    ax.text(x + w / 2, y + h / 2, text, ha="center", va="center", fontsize=size, color=INK, weight="bold" if bold else "normal")


def arrow(a, b, color=GREY):
    ax.annotate("", xy=b, xytext=a, arrowprops=dict(arrowstyle="-|>", color=color, lw=1.8, shrinkA=0, shrinkB=0))


box(1, 23, 17, 16, "k6 load\ngenerator\n(5G CDR traffic)\n\nseparate machine", size=9)
box(27, 36, 52, 24, edge=BLUE, fill="#f3f8fe", title="VNF: Ubuntu VM")
box(30, 41, 18, 11, "nftables\nhost firewall", BLUE)
box(55, 41, 21, 11, "HAProxy\nsystemd service", BLUE)
box(27, 2, 52, 28, edge=ORANGE, fill="#fef6f1", title="CNF: Ubuntu VM + K3s")
box(30, 10, 18, 12, "NodePort\nService", ORANGE)
box(56.5, 8.5, 21, 12, "", ORANGE)
box(55, 10, 21, 12, "HAProxy pods\n(Deployment)", ORANGE)
ax.text(53, 5, "NetworkPolicy filters pod traffic; HPA scales pods", ha="center", va="center", fontsize=9.5, color=INK)
box(88, 9, 31, 44, edge=GREY, fill="#f7f7f7", title="Shared backend VM")
box(91, 35, 25, 9, "CHF 1 (FastAPI)\nport 8001")
box(91, 24, 25, 9, "CHF 2 (FastAPI)\nport 8002")
box(91, 12, 25, 7, "PostgreSQL")
arrow((18, 34), (30, 46), BLUE); arrow((48, 46.5), (55, 46.5), BLUE); arrow((76, 46.5), (88, 38), BLUE)
arrow((18, 28), (30, 16), ORANGE); arrow((48, 16), (55, 16), ORANGE); arrow((77.5, 16), (88, 25), ORANGE)
arrow((103.5, 24), (103.5, 19))
ax.text(53, 33, "same VM size, same haproxy.cfg, tested one at a time", ha="center", va="center", fontsize=10, style="italic", color=GREY)
for ext in ("png", "svg"):
    fig.savefig(f"charts/architecture.{ext}", dpi=200, bbox_inches="tight", facecolor="white")
