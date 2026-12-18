# Big data: millions of points

rbplot has three tools for large data, and you can combine them.

## 1. Static output that stays small

Line series over 2,500 points are downsampled with LTTB (or `downsample: :minmax` for an
exact per-pixel envelope). Scatter layers over 4,000 points become one embedded image.
`ax.datashade` bins every point into pixels and colours the counts, so a million points
render in about a second and the file size does not grow with the data.

```ruby
ax.datashade(xs, ys, how: :eq_hist)       # or :log, :linear; kind: :line for many series
ax.plot(t, v, downsample: :minmax)        # spikes are never lost
```

## 2. Interactive: WebGL

`fig.to_webgl_html` keeps every point and draws point and line series on the GPU. Axes,
labels and legends stay crisp SVG and re-tick as you zoom.

```ruby
fig, ax = Rbplot.subplots
ax.scatter(xs, ys, alpha: 0.15, size: 1.5)
ax.plot(t, v, linewidth: 1.2)
File.write("explore.html", fig.to_webgl_html)        # or fig.save("explore.html", backend: :webgl)
```

In the browser: scroll to zoom (Shift for x only, Alt for y only), drag to pan, Shift+drag
to zoom to a box, double-click or `0` to reset, arrow keys and `+`/`-` from the keyboard.
Hover shows the nearest point. Browsers without WebGL2 get the same picture from Canvas 2D.

Data travels as Float32 relative to the centre of the view: about 8 bytes per point,
so a million points is roughly a 12 MB page (compress it; it gzips well). In Rails:

```erb
<%= rbplot_chart(interactive: :webgl) { |fig, ax| ax.scatter(@x, @y) } %>
```

Bars, areas and annotations in the same axes stay SVG and follow the zoom. Line dashes are
drawn solid on the GPU, and polar, 3D, categorical and symlog axes fall back to SVG.

## 3. Faster Ruby: rbplot-native

```ruby
gem "rbplot-native"   # optional; needs a C compiler
```

| Benchmark | Ruby | native |
|---|---:|---:|
| datashade 1M points (PNG) | 1.06 s | 0.22 s |
| scatter 100k points (PNG) | 0.85 s | 0.20 s |
| line 1M points, LTTB (SVG) | 1.41 s | 0.60 s |
| KDE of 200k values | 1.25 s | 0.19 s |
| network, 300 nodes | 2.91 s | 0.14 s |

The extension repeats the Ruby arithmetic exactly, so the output is bit-for-bit the same.
CI runs the whole test suite, golden images included, against both. `RBPLOT_NATIVE=0`
turns it off.
