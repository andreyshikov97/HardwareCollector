# -*- coding: utf-8 -*-
"""Generate charts for the HwCollector 1.0.3 presentation."""
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager as fm

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "assets")
os.makedirs(ASSETS, exist_ok=True)

FONT_DIR = r"C:\Windows\Fonts"
for f in ("segoeui.ttf", "segoeuib.ttf", "seguisb.ttf", "segoeuil.ttf"):
    p = os.path.join(FONT_DIR, f)
    if os.path.exists(p):
        fm.fontManager.addfont(p)

plt.rcParams.update({
    "font.family": "Segoe UI",
    "font.size": 11,
    "text.color": "#1E293B",
    "axes.labelcolor": "#475569",
    "xtick.color": "#475569",
    "ytick.color": "#475569",
    "figure.facecolor": "white",
    "axes.facecolor": "white",
    "savefig.facecolor": "white",
})


def donut_items():
    data = [
        ("CPU", 12, "#2563EB"),
        ("Плата", 9, "#6366F1"),
        ("Накопители", 9, "#0D9488"),
        ("Память", 8, "#8B5CF6"),
        ("Охлаждение", 9, "#06B6D4"),
        ("Система", 6, "#0EA5E9"),
        ("Напряжения", 6, "#F59E0B"),
        ("GPU", 5, "#EC4899"),
        ("Платформа", 4, "#3B82F6"),
        ("Коллектор", 4, "#475569"),
        ("Сводка", 4, "#64748B"),
        ("Master JSON", 1, "#94A3B8"),
    ]
    fig, ax = plt.subplots(figsize=(7.6, 4.35), dpi=220)
    fig.subplots_adjust(left=0.01, right=0.57, top=0.98, bottom=0.02)
    values = [d[1] for d in data]
    colors = [d[2] for d in data]
    wedges, _ = ax.pie(
        values, colors=colors, startangle=90, counterclock=False,
        wedgeprops=dict(width=0.36, edgecolor="white", linewidth=2.2),
    )
    ax.text(0, 0.10, "77", ha="center", va="center", fontsize=34,
            fontweight="bold", color="#0B1F3A")
    ax.text(0, -0.20, "item в State", ha="center", va="center",
            fontsize=10.5, color="#64748B")
    labels = [f"{name} — {val}" for name, val, _ in data]
    ax.legend(
        wedges, labels, loc="center left", bbox_to_anchor=(0.97, 0.5),
        frameon=False, fontsize=11.4, handlelength=0.9, handleheight=0.9,
        labelspacing=0.62, borderaxespad=0.0,
    )
    ax.set_aspect("equal")
    out = os.path.join(ASSETS, "chart_items_donut.png")
    fig.savefig(out, dpi=220, transparent=False)
    plt.close(fig)
    return out


def load_chart():
    hosts = ["1 000 хостов", "5 000 хостов", "10 000 хостов"]
    # V = 183 сохраняемых значений State на опрос: 76 dependent из шаблона + 107 LLD discovered на стенде.
    # Inventory (129 значений) пишется раз в 12 ч и добавляет ~3 знач./с на 1 000 хостов.
    series = {
        "1 мин": ([3050, 15250, 30500], "#EF4444"),
        "5 мин": ([610, 3050, 6100], "#2563EB"),
        "15 мин": ([203, 1017, 2033], "#14B8A6"),
    }
    fig, ax = plt.subplots(figsize=(7.3, 3.75), dpi=220)
    fig.subplots_adjust(left=0.105, right=0.985, top=0.86, bottom=0.13)
    n = len(series)
    group_w = 0.78
    bar_w = group_w / n
    xs = range(len(hosts))
    for i, (label, (vals, color)) in enumerate(series.items()):
        offsets = [x - group_w / 2 + bar_w * (i + 0.5) for x in xs]
        bars = ax.bar(offsets, vals, width=bar_w * 0.88, color=color,
                      label=label, zorder=3)
        for b, v in zip(bars, vals):
            ax.text(b.get_x() + b.get_width() / 2, v + 420,
                    f"{v:,}".replace(",", " "), ha="center", va="bottom",
                    fontsize=8.4, color="#334155", fontweight="bold")
    ax.set_xticks(list(xs))
    ax.set_xticklabels(hosts, fontsize=10.5)
    ax.set_ylabel("значений в секунду", fontsize=10)
    ax.set_ylim(0, 33000)
    ax.yaxis.grid(True, color="#E2E8F0", linewidth=0.8, zorder=0)
    ax.set_axisbelow(True)
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color("#CBD5E1")
    ax.tick_params(axis="y", labelsize=9, length=0)
    ax.tick_params(axis="x", length=0, pad=6)
    ax.set_yticks([0, 10000, 20000, 30000])
    ax.set_yticklabels(["0", "10 000", "20 000", "30 000"])
    ax.legend(loc="upper left", bbox_to_anchor=(0.0, 1.13), ncol=3,
              frameon=False, fontsize=10.2, handlelength=0.9, columnspacing=1.4)
    out = os.path.join(ASSETS, "chart_load.png")
    fig.savefig(out, dpi=220)
    plt.close(fig)
    return out


def smart_health():
    disks = [
        ("ST4000VX000-1F4168 · HDD", 75, "ATA WMI", "#16A34A"),
        ("TOSHIBA DT01ACA200 · HDD", 100, "ATA WMI", "#16A34A"),
        ("MB1000GCWCV · HDD", 100, "ATA WMI", "#16A34A"),
        ("KINGSTON SA2000M8250G · NVMe", 74, "LHM NVMe", "#2563EB"),
    ]
    fig, ax = plt.subplots(figsize=(6.9, 2.75), dpi=220)
    fig.subplots_adjust(left=0.36, right=0.90, top=0.96, bottom=0.10)
    names = [d[0] for d in disks][::-1]
    vals = [d[1] for d in disks][::-1]
    colors = [d[3] for d in disks][::-1]
    bars = ax.barh(names, vals, color=colors, height=0.56, zorder=3)
    for b, v in zip(bars, vals):
        ax.text(v + 1.5, b.get_y() + b.get_height() / 2, f"{v}%",
                va="center", ha="left", fontsize=11, fontweight="bold",
                color="#1E293B")
    ax.set_xlim(0, 108)
    ax.set_xticks([0, 25, 50, 75, 100])
    ax.set_xticklabels(["0", "25", "50", "75", "100%"], fontsize=8.5)
    ax.tick_params(axis="y", labelsize=9, length=0)
    ax.tick_params(axis="x", length=0, colors="#94A3B8")
    ax.xaxis.grid(True, color="#E2E8F0", linewidth=0.8, zorder=0)
    ax.set_axisbelow(True)
    for side in ("top", "right", "left", "bottom"):
        ax.spines[side].set_visible(False)
    out = os.path.join(ASSETS, "chart_smart_health.png")
    fig.savefig(out, dpi=220)
    plt.close(fig)
    return out


if __name__ == "__main__":
    for fn in (donut_items, load_chart, smart_health):
        print(fn())
