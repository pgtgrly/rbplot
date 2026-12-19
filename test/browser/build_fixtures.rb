# frozen_string_literal: true

# Writes HTML fixtures for test/browser/interactive.test.js (run by the CI browser job).
$LOAD_PATH.unshift(File.expand_path("../../lib", __dir__))
Dir[File.expand_path("../../gems/*/lib", __dir__)].each { |dir| $LOAD_PATH.unshift(dir) } # rbplot-maps
require "rbplot"
require "json"

out = ARGV[0] || File.expand_path("../../tmp/browser", __dir__)
Dir.mkdir(File.dirname(out)) unless Dir.exist?(File.dirname(out))
Dir.mkdir(out) unless Dir.exist?(out)
page = ->(body) { %(<!doctype html><meta charset="utf-8"><body style="margin:20px;background:#fff">#{body}</body>) }

fig, ax = Rbplot.subplots(figsize: [7, 3.5])
days = (0...120).map { |d| Time.utc(2025, 1, 1) + d * 86_400 }
ax.plot(days, (0...120).map { |i| 100 + i + 20 * Math.sin(i / 5.0) }, label: "signups",
                                                                       tooltip: "%{x}: %{y} signups", href: "#day-%{x}")
File.write(File.join(out, "zoom.html"), page.call(fig.to_interactive_html(nonce: "n0nce")))

linked = %w[A B].map do |name|
  f, a = Rbplot.subplots(figsize: [6, 3])
  a.title = name
  a.plot((0..100).to_a, (0..100).map { |i| Math.sin(i / 8.0) * 10 + i })
  f.to_interactive_html(link: "group-1")
end
File.write(File.join(out, "linked.html"), page.call(linked.join))

# Vega-Lite exports, checked against the official compiler by vega_lite.test.mjs.
exports = {}
f1, a1 = Rbplot.subplots
a1.plot([1, 2, 3], [3, 1, 2], label: "visits")
a1.scatter([1, 2], [2, 2])
exports["line_and_points"] = f1.to_vega_lite
f2, a2 = Rbplot.subplots
a2.bar(%w[a b c], [1, 2, 3])
exports["bars"] = f2.to_vega_lite
f3, a3 = Rbplot.subplots
a3.pie({ "x" => 1, "y" => 2 })
exports["pie"] = f3.to_vega_lite
f4, a4 = Rbplot.subplots
a4.hist([1, 2, 2, 3, 3, 3, 4])
exports["hist"] = f4.to_vega_lite
f5, (b1, b2) = Rbplot.subplots(1, 2)
b1.bar(%w[a b], [1, 2])
b2.heatmap([[1, 2], [3, 4]])
exports["concat_heatmap"] = f5.to_vega_lite
File.write(File.join(out, "vega_lite_exports.json"), JSON.generate(exports))
puts out

# WebGL widget (webgl.test.js): 300k points next to a line with SVG bars beneath it, a log
# axis and a datetime axis.
rng = Random.new(5)
gx = Array.new(300_000) { rng.rand * 10 }
gy = gx.map { |v| Math.sin(v) * 2 + (rng.rand - 0.5) }
gl_fig, gl_axs = Rbplot.subplots(2, 2, figsize: [10, 7])
gl_axs[0][0].scatter(gx, gy, alpha: 0.2, size: 1.5, label: "dense")
lx = (0...50_000).map { |i| i * 0.004 }
gl_axs[0][1].bar([40, 120], [1.0, 0.6], width: 30, color: "#d4d4d8", label: "bars")
gl_axs[0][1].plot(lx, lx.map { |v| Math.sin(v) }, label: "wave", linewidth: 2)
gl_axs[1][0].scatter((1..2000).map { |i| i * 1.7 }, (1..2000).map { |i| 10**(i / 500.0) }, c: (1..2000).to_a, size: 3)
gl_axs[1][0].set_yscale(:log)
gl_axs[1][1].plot((0...500).map { |d| Time.utc(2024, 1, 1) + d * 86_400 }, (0...500).map { |i| Math.cos(i / 40.0) }, label: "daily")
File.write(File.join(out, "webgl.html"), page.call(gl_fig.to_webgl_html(nonce: "n0nce")))

# Live WebGL chart (live.test.js): a time series that follows a 60-second window.
live_fig, live_ax = Rbplot.subplots(figsize: [8, 3.5])
t0 = Time.utc(2026, 1, 1, 12)
live_ax.plot((0...60).map { |i| t0 + i }, (0...60).map { |i| Math.sin(i / 6.0) }, label: "load")
File.write(File.join(out, "live.html"), page.call(live_fig.to_webgl_html(live: "metrics", window: 60, max_points: 500)))

# Linked brushing (brush.test.js): two views of the same 3,000 rows.
brush_rng = Random.new(8)
bx = Array.new(3000) { brush_rng.rand * 10 }
by = bx.map { |v| v * 0.8 + brush_rng.rand * 3 }
bz = bx.map { |v| Math.sin(v) * 4 + brush_rng.rand }
views = [[bx, by, "y"], [bx, bz, "z"]].map do |xs, ys, name|
  f, a = Rbplot.subplots(figsize: [5, 3.5])
  a.title = "x against #{name}"
  a.scatter(xs, ys, size: 2.5, alpha: 0.7)
  f.to_webgl_html(link: "rows")
end
File.write(File.join(out, "brush.html"), page.call(views.join))

# Map tiles (tiles.test.js): a mercator map with tiles from a local URL template (never fetched).
tile_fig = Rbplot.figure(width: 640, height: 480)
tile_ax = tile_fig.add_subplot
tile_ax.tiles("http://127.0.0.1:9/{z}/{x}/{y}.png", attribution: "Test tiles")
tile_ax.geo_scatter([72.88, 77.21, 88.36, 80.27], [19.07, 28.61, 22.57, 13.08], s: 60)
File.write(File.join(out, "tiles.html"), page.call(tile_fig.to_webgl_html))
