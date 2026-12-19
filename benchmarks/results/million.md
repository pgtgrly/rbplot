# A million points: rbplot vs matplotlib and plotly

Intel(R) Xeon(R) Processor @ 2.10GHz (4 cores), ruby 3.3.6 (2024-11-05 revision 75015d4c1f) [x86_64-linux], Python 3.13.18, matplotlib 3.11.2, plotly 7.2.0, numpy 2.5.5. 2026-12-19T06:47:43Z.

Each time runs from creating the figure to the finished output string, with the data already in memory (rbplot: Ruby Arrays of Floats; matplotlib and plotly: NumPy arrays). Data: x = 1..n, y = sin(x / 10,000). Regenerate with `PYTHON=... ruby benchmarks/compare/report.rb`.

## rbplot

| points | chart | output | pure Ruby | rbplot-native | size |
|---:|---|---|---:|---:|---:|
| 1,000,000 | scatter | svg | 0.73 s | 0.13 s | 39 KB |
| 1,000,000 | scatter | png | 0.82 s | 0.23 s | 32 KB |
| 1,000,000 | scatter | html | 0.64 s | 0.13 s | 40 KB |
| 1,000,000 | scatter | interactive | 0.74 s | 0.15 s | 72 KB |
| 1,000,000 | line | svg | 0.59 s | 0.10 s | 41 KB |
| 1,000,000 | line | png | 0.78 s | 0.30 s | 75 KB |
| 1,000,000 | line | html | 0.80 s | 0.11 s | 41 KB |
| 1,000,000 | line | interactive | 0.57 s | 0.10 s | 74 KB |
| 10,000,000 | scatter | svg | 6.36 s | 1.23 s | 41 KB |
| 10,000,000 | scatter | png | 6.00 s | 1.37 s | 33 KB |
| 10,000,000 | scatter | html | 6.16 s | 1.20 s | 41 KB |
| 10,000,000 | scatter | interactive | 5.71 s | 1.15 s | 74 KB |
| 10,000,000 | line | svg | 5.13 s | 1.19 s | 45 KB |
| 10,000,000 | line | png | 6.33 s | 1.89 s | 161 KB |
| 10,000,000 | line | html | 6.48 s | 1.15 s | 45 KB |
| 10,000,000 | line | interactive | 6.11 s | 1.73 s | 78 KB |

## matplotlib and plotly, 1,000,000 points

| library | chart | output | time | size |
|---|---|---|---:|---:|
| matplotlib | scatter | svg | 13.70 s | 101.5 MB |
| matplotlib | scatter | png | 1.49 s | 22 KB |
| matplotlib | scatter rasterized | svg | 1.47 s | 30 KB |
| matplotlib | scatter rasterized | png | 1.56 s | 22 KB |
| matplotlib | hexbin | svg | 0.72 s | 2.3 MB |
| matplotlib | hexbin | png | 0.25 s | 227 KB |
| matplotlib | line | svg | 0.09 s | 28 KB |
| matplotlib | line | png | 0.14 s | 49 KB |
| plotly | scatter | html (cdn js) | 0.41 s | 23.3 MB |
| plotly | scatter | html (inline js) | 0.34 s | 27.9 MB |
| plotly | scatter gl | html (cdn js) | 0.26 s | 23.3 MB |
| plotly | scatter gl | html (inline js) | 0.32 s | 27.9 MB |
| plotly | line | html (cdn js) | 0.29 s | 23.3 MB |
| plotly | line | html (inline js) | 0.35 s | 27.9 MB |
| plotly | line gl | html (cdn js) | 0.32 s | 23.3 MB |
| plotly | line gl | html (inline js) | 0.36 s | 27.9 MB |

## Reading the numbers

- rbplot draws a scatter of more than 50,000 points as a density image (points per pixel), not one marker per point, and says so in the alt text and critique. Plain matplotlib `scatter` draws every marker, so its SVG holds a million paths. The closer comparisons are matplotlib's `rasterized=True` (markers drawn into an embedded image) and `hexbin` (binned density).
- rbplot thins lines above 100,000 points to a min/max envelope at two buckets per pixel column; matplotlib simplifies paths too (`path.simplify`), in C, and is several times faster on lines.
- plotly sends every point to the browser (base64 Float64 arrays); `to_html` here excludes the plotly.js bundle in the `cdn` rows. rbplot's `to_html` and `to_interactive_html` send the density image or envelope; its `to_webgl_html` sends every point as Float32 (about 10.7 MB at 1M points) for zooming to full resolution.
