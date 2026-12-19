# arena-requires: matplotlib numpy
"""Arena adapter for matplotlib: draws every task with default settings.

    python benchmarks/arena/adapters/matplotlib_adapter.py tasks.json out/matplotlib
"""
import io, json, os, sys, time
from datetime import datetime

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


def dates(xs):
    return [datetime.fromisoformat(v.replace("Z", "")) for v in xs]


def num(ys):
    return [np.nan if v is None else v for v in ys]


def draw(t):
    fig, ax = plt.subplots()
    k = t["kind"]
    if k == "bar":
        ax.bar(t["x"], t["y"])
    elif k == "barh":
        ax.barh(t["x"], t["y"])
    elif k == "line":
        ax.plot(t["x"] if t.get("x_is_seconds") else dates(t["x"]), num(t["y"]))
    elif k == "multi_line":
        for name, ys in t["series"].items():
            ax.plot(dates(t["x"]), ys, label=name)
        ax.legend()
    elif k == "area":
        ax.fill_between(dates(t["x"]), t["y"])
    elif k == "scatter":
        ax.scatter(t["x"], t["y"])
    elif k == "scatter_log":
        ax.scatter(t["x"], t["y"])
        ax.set_xscale("log")
        ax.set_yscale("log")
    elif k == "hist":
        ax.hist(t["values"])
    elif k == "stacked_bar":
        bottom = np.zeros(len(t["categories"]))
        for name, vals in t["series"].items():
            ax.bar(t["categories"], vals, bottom=bottom, label=name)
            bottom += np.array(vals)
        ax.legend()
    elif k == "grouped_bar":
        n = len(t["series"])
        x = np.arange(len(t["categories"]))
        w = 0.8 / n
        for i, (name, vals) in enumerate(t["series"].items()):
            ax.bar(x + i * w - 0.4 + w / 2, vals, w, label=name)
        ax.set_xticks(x, t["categories"])
        ax.legend()
    elif k == "pie":
        ax.pie(t["values"], labels=t["labels"])
    elif k == "heatmap":
        im = ax.imshow(t["z"])
        ax.set_xticks(range(len(t["xlabels"])), t["xlabels"])
        ax.set_yticks(range(len(t["ylabels"])), t["ylabels"])
        fig.colorbar(im)
    elif k == "boxplot":
        ax.boxplot(t["groups"], tick_labels=t["labels"])
    else:
        raise ValueError(k)
    ax.set_title(t["title"])
    if t.get("xlabel"):
        ax.set_xlabel(t["xlabel"])
    if t.get("ylabel"):
        ax.set_ylabel(t["ylabel"])
    return fig


def render(fig, fmt):
    buf = io.BytesIO()
    fig.savefig(buf, format=fmt)
    plt.close(fig)
    return buf.getvalue()


def main(tasks_path, out):
    os.makedirs(out, exist_ok=True)
    tasks = json.load(open(tasks_path, encoding="utf-8"))["tasks"]
    meta = {}
    for t in tasks:
        runs = []
        for _ in range(3):
            t0 = time.perf_counter()
            svg = render(draw(t), "svg")
            runs.append((time.perf_counter() - t0, svg))
        open(os.path.join(out, t["id"] + ".svg"), "wb").write(runs[0][1])
        open(os.path.join(out, t["id"] + ".png"), "wb").write(render(draw(t), "png"))
        meta[t["id"]] = {"render_ms": round(sorted(r[0] for r in runs)[1] * 1000, 1),
                         "deterministic": len({r[1] for r in runs}) == 1}
    json.dump({"library": "matplotlib", "version": matplotlib.__version__, "tasks": meta},
              open(os.path.join(out, "meta.json"), "w"), indent=2)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
