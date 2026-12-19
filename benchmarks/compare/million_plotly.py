"""Plotly counterpart of benchmarks/million.rb: the same 1M-point scatter and line to a
standalone HTML string (fig.to_html), with SVG traces (go.Scatter) and WebGL traces
(go.Scattergl), timed from figure creation, data already in memory.

    python benchmarks/compare/million_plotly.py [n] > plotly.json

include_plotlyjs="cdn" keeps the ~4.6 MB plotly.js bundle out of the byte counts, so
sizes are the chart and its data; "inline" rows add the bundle (a self-contained file).
Plotly sends every point to the browser; rbplot's to_interactive_html sends a density
image and its to_webgl_html sends every point as Float32.
"""
import json
import sys
import time

import numpy as np

import plotly
import plotly.graph_objects as go

N = int(sys.argv[1]) if len(sys.argv) > 1 else 1_000_000
# NumPy arrays: each library's natural input (rbplot gets plain Ruby Arrays of Floats).
xs = np.arange(1, N + 1, dtype=np.float64)
ys = np.sin(xs / 1e4)

cases = {
    "scatter": lambda: go.Scatter(x=xs, y=ys, mode="markers"),
    "scatter gl": lambda: go.Scattergl(x=xs, y=ys, mode="markers"),
    "line": lambda: go.Scatter(x=xs, y=ys, mode="lines"),
    "line gl": lambda: go.Scattergl(x=xs, y=ys, mode="lines"),
}
results = []
for chart, trace in cases.items():
    for js in ("cdn", "inline"):
        start = time.perf_counter()
        fig = go.Figure(trace())
        html = fig.to_html(include_plotlyjs=js, full_html=True)
        seconds = time.perf_counter() - start
        size = len(html.encode("utf-8"))
        results.append({"library": "plotly", "points": N, "chart": chart, "format": f"html ({js} js)",
                        "seconds": round(seconds, 3), "bytes": size})
        print(f"{chart:12s} {js:6s} {seconds:8.3f}s {size:12d} bytes", file=sys.stderr)

print(json.dumps({"plotly": plotly.__version__, "results": results}))
