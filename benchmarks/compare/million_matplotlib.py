"""Matplotlib counterpart of benchmarks/million.rb: the same 1M-point scatter and line,
timed from figure creation to the finished SVG / PNG bytes (data already in memory).

    python benchmarks/compare/million_matplotlib.py [n] > matplotlib.json

Matplotlib draws every marker; rbplot aggregates big scatters into a density image. So
besides plain scatter this also times the closest like-for-like options: rasterized=True
(markers drawn into an embedded image in the SVG) and hexbin (binned density).
"""
import io
import json
import sys
import time

import numpy as np

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

N = int(sys.argv[1]) if len(sys.argv) > 1 else 1_000_000
# NumPy arrays: each library's natural input (rbplot gets plain Ruby Arrays of Floats).
xs = np.arange(1, N + 1, dtype=np.float64)
ys = np.sin(xs / 1e4)


def render(draw, fmt):
    start = time.perf_counter()
    fig, ax = plt.subplots(figsize=(7.2, 4.5), dpi=100)
    draw(ax)
    buf = io.BytesIO()
    fig.savefig(buf, format=fmt)
    plt.close(fig)
    return time.perf_counter() - start, len(buf.getvalue())


cases = {
    "scatter": lambda ax: ax.scatter(xs, ys),
    "scatter rasterized": lambda ax: ax.scatter(xs, ys, rasterized=True),
    "hexbin": lambda ax: ax.hexbin(xs, ys, gridsize=120, bins="log"),
    "line": lambda ax: ax.plot(xs, ys),
}
results = []
for chart, draw in cases.items():
    for fmt in ("svg", "png"):
        seconds, size = render(draw, fmt)
        results.append({"library": "matplotlib", "points": N, "chart": chart, "format": fmt,
                        "seconds": round(seconds, 3), "bytes": size})
        print(f"{chart:20s} {fmt:4s} {seconds:8.3f}s {size:12d} bytes", file=sys.stderr)

print(json.dumps({"matplotlib": matplotlib.__version__, "results": results}))
