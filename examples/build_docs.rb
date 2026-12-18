#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates the self-contained GitHub Pages documentation & live gallery (`docs/index.html`)
# using real Rbplot-rendered SVGs, pure-Ruby PNG, vector PDF, GIF89a animation, and Braille output.
#
# Run: ruby examples/build_docs.rb [target_html_path]

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "date"
require "fileutils"
require "rbplot"

target_path = ARGV[0] || File.expand_path("../docs/index.html", __dir__)
FileUtils.mkdir_p(File.dirname(target_path))

def esc_html(str)
  str.to_s.gsub(/[&<>]/, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;")
end

# 1. Theme-switchable Editorial SaaS MRR (smooth monotone splines + direct end-labels)
build_mrr = lambda do |theme|
  dates = (0...12).map { |i| Date.new(2026, i + 1, 1) }
  fig, ax = Rbplot.subplots(figsize: [7.8, 4.3], theme: theme)
  ax.title = "Net Monthly Recurring Revenue by Tier"
  ax.subtitle = "Trailing 12 months, USD thousands · smooth monotone splines · direct end-labels"
  ax.direct_labels = true
  ax.area(dates, [142, 158, 174, 192, 215, 238, 261, 289, 312, 344, 378, 416], smooth: true, label: "Enterprise")
  ax.plot(dates, [96, 104, 113, 121, 134, 146, 159, 171, 186, 202, 219, 238], "o-", markersize: 3.4, smooth: true, label: "Growth")
  ax.plot(dates, [54, 58, 61, 64, 68, 72, 75, 79, 83, 88, 92, 97], "--", smooth: true, label: "Starter")
  ax.yformatter = :currency
  fig.caption = "Source: Production billing ledger · rendered directly by Rbplot"
  fig
end

theme_svgs = %i[impeccable dark publication matplotlib].each_with_object({}) { |t, h| h[t] = build_mrr.call(t).to_svg }

# 2. Zero-CDN Interactive HTML Widget
fig_int, ax_int = Rbplot.subplots(figsize: [7.8, 4.1], theme: :impeccable)
ax_int.title = "Interactive Telemetry: Hover Plot or Click Legend Entries"
ax_int.subtitle = "Zero-CDN hairline crosshairs, tabular readout, and series isolation"
hrs = (1..24).to_a
ax_int.area(hrs, hrs.map { |h| (180 + 75 * Math.sin((h - 6) * Math::PI / 12.0) + h * 4).round(1) }, smooth: true, label: "API Req/s")
ax_int.plot(hrs, hrs.map { |h| (95 + 32 * Math.cos((h - 4) * Math::PI / 12.0) + h * 2.5).round(1) }, "o-", markersize: 3.2, label: "Cache Hits/s")
ax_int.plot(hrs, hrs.map { |h| (28 + 10 * Math.sin(h * 0.5)).round(1) }, "--", label: "Worker Jobs/s")
ax_int.xlabel = "Hour of Day (UTC)"
ax_int.ylabel = "Ops / sec"
interactive_widget = fig_int.to_interactive_html

# 3. SaaS Suite: Waterfall + Funnel + Calendar Heatmap + Inline Sparklines
fig_saas, (ax_wf, ax_fn) = Rbplot.subplots(1, 2, figsize: [10.4, 4.3], theme: :impeccable)
ax_wf.title = "Q4 MRR Bridge (Waterfall)"
ax_wf.subtitle = "Net movement from starting to ending ARR"
ax_wf.yformatter = :currency
ax_wf.waterfall({ "Start" => 120_000, "New" => 44_000, "Expand" => 19_500, "Churn" => -14_800 }, total_label: "End")

ax_fn.title = "Trial-to-Paid Conversion Funnel"
ax_fn.subtitle = "Overall share and step-to-step retention"
ax_fn.funnel({ "Visited" => 24_000, "Signed Up" => 6_200, "Activated" => 3_100, "Paid" => 960 })
saas_svg = fig_saas.to_svg

cal_start = Date.new(2026, 5, 1)
rng = Random.new(2026)
cal_data = (0...160).each_with_object({}) { |d, h| h[cal_start + d] = rng.rand < 0.2 ? 0 : (1 + (rng.rand * 14).to_i) }
fig_cal, ax_cal = Rbplot.subplots(width: 820, height: 215, theme: :impeccable)
ax_cal.title = "Daily Production Deployments (Calendar Heatmap)"
ax_cal.subtitle = "Drop-in for ActiveRecord + groupdate { Date => count } hashes"
ax_cal.calendar_heatmap(cal_data, cmap: :greens, colorbar_label: "Deploys")
cal_svg = fig_cal.to_svg

spark_rows = [
  ["API Gateway", "14.2 ms", "-18%", Rbplot.sparkline([21, 19, 20, 18, 17, 16, 15, 14.2], smooth: true, color: "#0f766e").to_svg],
  ["Checkout Worker", "31.8 ms", "-9%", Rbplot.sparkline([36, 35, 37, 34, 33, 34, 32, 31.8], smooth: true, color: "#1d4ed8").to_svg],
  ["Search Indexer", "84.5 ms", "+12%", Rbplot.sparkline([71, 74, 72, 76, 79, 81, 82, 84.5], smooth: true, color: "#be123c").to_svg]
]

# 4. Pure-Ruby 3D Projection: Shaded Surface + Helix Scatter3D
xs3 = (-7..7).map { |i| i * 0.45 }
ys3 = (-7..7).map { |i| i * 0.45 }
z3 = ys3.map { |y| xs3.map { |x| r = Math.hypot(x, y); r < 1e-6 ? 1.0 : Math.sin(r * 1.4) / (r * 1.4) } }
fig_3d, (ax3a, ax3b) = Rbplot.subplots(1, 2, projection: :"3d", figsize: [10.4, 4.7], theme: :impeccable)
ax3a.title = "3D Sinc Wave Surface"
ax3a.subtitle = "Lambertian shading + painter algorithm"
ax3a.view_init(elev: 29, azim: -56)
ax3a.plot_surface(xs3, ys3, z3, cmap: :viridis, colorbar_label: "z")
ax3a.xlabel = "X"
ax3a.ylabel = "Y"
ax3a.zlabel = "Z"

ts = (0..50).map { |i| i * 0.24 }
ax3b.title = "3D Helix Trajectory & Depth Scatter"
ax3b.subtitle = "plot3d + depth-shaded scatter3d"
ax3b.view_init(elev: 24, azim: -48)
ax3b.plot3d(ts.map { |t| Math.cos(t) }, ts.map { |t| Math.sin(t) }, ts, color: "#334155", linewidth: 1.5)
ax3b.scatter3d(ts.map { |t| Math.cos(t) }, ts.map { |t| Math.sin(t) }, ts, c: ts, cmap: :plasma, s: 4.0)
ax3b.xlabel = "cos(t)"
ax3b.ylabel = "sin(t)"
ax3b.zlabel = "t"
three_d_svg = fig_3d.to_svg

# 5. Scientific 2D: Marching Squares Contours + RK4 Streamplot
cxs = (-6..6).map { |i| i * 0.48 }
cys = (-6..6).map { |i| i * 0.48 }
cz = cys.map { |y| cxs.map { |x| Math.exp(-((x + 0.85)**2 + (y - 0.55)**2) * 0.52) - 0.85 * Math.exp(-((x - 1.1)**2 + (y + 0.65)**2) * 0.62) } }
fig_sci, (ax_c, ax_st) = Rbplot.subplots(1, 2, figsize: [10.4, 4.6], theme: :impeccable)
ax_c.title = "Dipole Potential $\\Phi(x, y)$"
ax_c.subtitle = "4-triangle Marching Squares contourf + contour"
ax_c.contourf(cxs, cys, cz, levels: 9, cmap: :rdylbu, colorbar_label: "Potential")
ax_c.contour(cxs, cys, cz, levels: 6, colors: "#18181b", linewidths: 0.75, clabel: true)
ax_c.xlabel = "x (cm)"
ax_c.ylabel = "y (cm)"

sxs = (-6..6).map { |i| i * 0.45 }
sys = (-6..6).map { |i| i * 0.45 }
su = sys.map { |y| sxs.map { |x| -y - 0.12 * x } }
sv = sys.map { |y| sxs.map { |x| x - 0.12 * y } }
ax_st.title = "Vortex Streamlines (RK4)"
ax_st.subtitle = "4th-order Runge-Kutta vector field integrator"
ax_st.streamplot(sxs, sys, su, sv, density: 1.0, cmap: :mako, colorbar: true, colorbar_label: "|v|")
ax_st.xlabel = "x"
ax_st.ylabel = "y"
scientific_svg = fig_sci.to_svg

# 6. Seaborn Statistical Suite: Jointplot + Ridgeline + Polar Radar
ns = ->(mu, sd, n) { Array.new(n) { mu + sd * (Array.new(6) { rng.rand }.sum - 3.0) } }
jx = ns.call(42.0, 9.0, 120)
jy = jx.map { |v| 18.0 + 0.85 * v + (rng.rand - 0.5) * 18.0 }
joint_svg = Rbplot.jointplot(jx, jy, kind: :reg, xlabel: "Concurrent Users", ylabel: "CPU Load (%)",
                               title: "Seaborn-Style Jointplot (OLS + Marginal KDEs)",
                               figsize: [6.4, 5.2], theme: :impeccable).to_svg

fig_p, ax_p = Rbplot.subplots(1, 1, projection: :polar, figsize: [5.4, 4.4], theme: :impeccable)
ax_p.title = "Polar Capability Radar"
ax_p.subtitle = "Native projection: :polar with polygon fills"
ax_p.set_theta_zero_location(:N)
ax_p.set_theta_direction(-1)
cats = %w[ZeroDeps Backends 3D&Stats Craft Rails Speed]
thetas = (0...cats.length).map { |i| i * 2.0 * Math::PI / cats.length }
ax_p.set_thetagrids(thetas.map { |t| t * 180.0 / Math::PI }, cats)
ax_p.fill(thetas, [99, 98, 95, 96, 98, 94], label: "Rbplot 0.1")
ax_p.fill(thetas, [35, 45, 70, 52, 25, 80], label: "Legacy C Ext")
polar_svg = fig_p.to_svg

fig_rgo, ax_rgo = Rbplot.subplots(figsize: [5.6, 4.4], theme: :impeccable)
ax_rgo.title = "Latency Ridgeline (Joyplot)"
ax_rgo.subtitle = "Overlapping Silverman KDE distributions"
ax_rgo.ridgeline({
  "v3.1" => ns.call(36.0, 5.2, 90),
  "v3.2" => ns.call(29.0, 4.5, 90),
  "v3.3" => ns.call(22.5, 3.8, 90),
  "v3.4" => ns.call(17.0, 3.0, 90)
}, cmap: :mako)
ax_rgo.xlabel = "Response Time (ms)"
ridgeline_svg = fig_rgo.to_svg

# 7. Pure-Ruby CSS SVG + GIF89a Animation
ax_xs = (0..32).map { |i| i * 0.2 }
anim = Rbplot.animate(frames: 0...10, fps: 7, width: 480, height: 260, theme: :impeccable) do |_f, ax, i|
  phase = i * (2.0 * Math::PI / 10.0)
  ax.title = "Damped Harmonic Wave (Pure-Ruby Animation)"
  ax.subtitle = "Zero-JS CSS @keyframes SVG & LZW GIF89a export"
  ax.area(ax_xs, ax_xs.map { |x| Math.exp(-0.2 * x) * Math.sin(x * 1.4 - phase) }, color: "#0f766e")
  ax.set_ylim(-1.1, 1.1)
end
anim_svg = anim.to_svg
anim_gif = anim.to_gif
anim_gif_b64 = [anim_gif].pack("m0")

# 8. Multi-backend proof (same Figure -> 2x Retina VectorFont PNG, PDF 1.4, Braille Terminal)
proof_fig = build_mrr.call(:impeccable)
png_bin = proof_fig.to_png(native: false, scale: 2)
pdf_bin = proof_fig.to_pdf
proof_png_uri = "data:image/png;base64,#{[png_bin].pack('m0')}"
proof_pdf_b64 = [pdf_bin].pack("m0")
proof_term = esc_html(proof_fig.to_terminal(cols: 74, rows: 19, color: false))

# 9. Agent-Native SOTA Proof: live zero-vision-token critique + statistical description + Auto-Storytelling
agent_audit = proof_fig.critique
agent_desc = proof_fig.describe
agent_audit_md = esc_html(agent_audit.to_markdown)
agent_desc_alt = esc_html(agent_desc.alt_text)

fig_story, ax_stry = Rbplot.subplots(figsize: [7.8, 4.1], theme: :impeccable)
ax_stry.title = "Auto-Storytelling: CUSUM Changepoint & Anomaly Detection"
ax_stry.subtitle = "Generated via fig.annotate_insights! — zero manual coordinates"
ax_stry.area((1..16).to_a, [42, 44, 43, 45, 44, 46, 45, 68, 71, 73, 72, 118, 76, 78, 79, 82], smooth: true, label: "Daily Signups")
ax_stry.xlabel = "Day"
ax_stry.ylabel = "Signups"
fig_story.annotate_insights!(max_per_axes: 2)
story_svg = fig_story.to_svg

# 10. Better-Than-Matplotlib Executive Suite: Sankey + Treemap + Cohort Retention + Bullet
fig_exec1, (ax_sk, ax_tm) = Rbplot.subplots(1, 2, figsize: [10.6, 4.3], theme: :impeccable)
ax_sk.title = "Revenue Funnel & Retention Flow (Sankey)"
ax_sk.subtitle = "Topological column layout + cubic-Bézier ribbons"
ax_sk.sankey([
  ["Organic", "Trial", 420], ["Paid Ads", "Trial", 280], ["Partner", "Trial", 140],
  ["Trial", "Pro", 390], ["Trial", "Enterprise", 160], ["Trial", "Churned", 290]
])
ax_tm.title = "Cloud Spend Breakdown (Squarified Treemap)"
ax_tm.subtitle = "Bruls-Huizing-van Wijk layout + auto WCAG tile contrast"
ax_tm.treemap({
  "Compute" => 440_000, "Database" => 260_000, "Storage" => 155_000,
  "CDN" => 112_000, "Observability" => 84_000, "Auth" => 42_000
})
exec1_svg = fig_exec1.to_svg

fig_exec2, (ax_ch, ax_bl) = Rbplot.subplots(1, 2, figsize: [10.6, 4.1], theme: :impeccable)
ax_ch.title = "Monthly Cohort Retention Triangle"
ax_ch.subtitle = "Sample size column + auto WCAG % cells"
ax_ch.cohort_heatmap({
  "Jan 26" => { size: 480, values: [100, 76, 65, 58, 54, 51] },
  "Feb 26" => { size: 520, values: [100, 79, 68, 62, 59] },
  "Mar 26" => { size: 610, values: [100, 82, 73, 67] },
  "Apr 26" => { size: 690, values: [100, 85, 76] },
  "May 26" => { size: 740, values: [100, 88] }
})
ax_bl.title = "Executive KPI Scorecard (Bullet Chart)"
ax_bl.subtitle = "Qualitative bands + actual bar + target tick"
ax_bl.bullet([
  { label: "ARR", unit: "USD k", actual: 416, target: 390, ranges: [250, 360, 480] },
  { label: "NRR", unit: "%", actual: 118, target: 115, ranges: [95, 110, 130] },
  { label: "p95 SLA", unit: "%", actual: 99.6, target: 99.5, ranges: [97, 99, 100] }
])
exec2_svg = fig_exec2.to_svg

# 11. AI/ML Diagnostics & Observability: ROC Curve + Confusion Matrix + Latency Fan + FacetGrid
fig_ml, (ax_roc, ax_cm) = Rbplot.subplots(1, 2, figsize: [10.6, 4.4], theme: :impeccable)
ax_roc.title = "Classifier ROC Curve (Exact Trapezoidal AUC)"
y_true = [1, 1, 1, 1, 1, 1, 0, 1, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]
y_score_a = [0.97, 0.94, 0.89, 0.85, 0.81, 0.76, 0.72, 0.69, 0.58, 0.54, 0.48, 0.41, 0.39, 0.32, 0.25, 0.19, 0.14, 0.09, 0.05, 0.02]
y_score_b = [0.88, 0.79, 0.74, 0.68, 0.61, 0.52, 0.66, 0.58, 0.55, 0.44, 0.51, 0.49, 0.36, 0.42, 0.31, 0.29, 0.22, 0.18, 0.12, 0.08]
ax_roc.roc_curve(y_true, y_score_a, label: "XGBoost v4")
ax_roc.roc_curve(y_true, y_score_b, label: "Baseline", fill: false)
ax_cm.title = "Confusion Matrix (Row-Normalized Recall)"
ax_cm.confusion_matrix([[84, 6, 2], [5, 79, 8], [1, 4, 91]], labels: %w[Low Med High], normalize: true)
ml_svg = fig_ml.to_svg

fig_fan, ax_fan = Rbplot.subplots(figsize: [7.8, 4.0], theme: :impeccable)
ax_fan.title = "API Gateway Latency Percentile Fan Chart"
ax_fan.subtitle = "p10–p90 outer band, p25–p75 IQR, p50 median & p99 tail"
f_hrs = (0..11).to_a
f_p50 = [18, 17, 16, 19, 24, 31, 36, 33, 29, 25, 21, 19]
ax_fan.fan_chart(
  f_hrs, p50: f_p50,
  p10: f_p50.map { |v| (v * 0.62).round(1) }, p90: f_p50.map { |v| (v * 1.48).round(1) },
  p25: f_p50.map { |v| (v * 0.80).round(1) }, p75: f_p50.map { |v| (v * 1.22).round(1) },
  p99: f_p50.map { |v| (v * 2.1).round(1) }
)
ax_fan.xlabel = "Hour (UTC)"
ax_fan.ylabel = "Latency (ms)"
fan_svg = fig_fan.to_svg

facet_rows = %w[Americas EMEA APAC].each_with_index.flat_map do |reg, ri|
  (1..6).map { |m| { region: reg, month: m, mrr: (30 + ri * 18) + m * (6 + ri * 3) + (m % 2) * 3 } }
end
facet_svg = Rbplot.facet(facet_rows, col: :region, kind: :area, x: :month, y: :mrr, smooth: true,
                                     title: "Small Multiples via Rbplot.facet (Shared Y Axis)",
                                     figsize: [10.4, 3.6], theme: :impeccable).to_svg

spark_table_rows = spark_rows.map do |svc, lat, delta, svg|
  delta_color = delta.start_with?("-") ? "#0f766e" : "#be123c"
  <<~ROW
    <tr>
      <td style="padding:10px 12px;font-weight:600;">#{svc}</td>
      <td style="padding:10px 12px;text-align:right;font-variant-numeric:tabular-nums;">#{lat}</td>
      <td style="padding:10px 12px;text-align:right;font-weight:600;color:#{delta_color};font-variant-numeric:tabular-nums;">#{delta}</td>
      <td style="padding:8px 12px;text-align:right;">#{svg}</td>
    </tr>
  ROW
end.join

html = <<~HTML
  <!DOCTYPE html>
  <html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>Rbplot — Agent-Native, Matplotlib-Grade Plotting for Ruby &amp; Rails</title>
    <style>
      :root {
        --bg: var(--background, #f6f5f1);
        --surface: var(--card, #ffffff);
        --ink: var(--foreground, #18181b);
        --muted: var(--muted-foreground, #52525b);
        --line: var(--border, #e4e2dc);
        --accent: #0f766e;
        --accent-ink: #ffffff;
        --code-bg: #111318;
        --code-ink: #e5e7eb;
      }
      @media (prefers-color-scheme: dark) {
        :root {
          --bg: var(--background, #0d0f13);
          --surface: var(--card, #14171e);
          --ink: var(--foreground, #f4f4f5);
          --muted: var(--muted-foreground, #a1a1aa);
          --line: var(--border, #262b36);
          --accent: #2dd4bf;
          --accent-ink: #0f172a;
        }
      }
      * { box-sizing: border-box; }
      body {
        margin: 0;
        background: var(--bg);
        color: var(--ink);
        font-family: 'Plus Jakarta Sans', 'DM Sans', -apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif;
        -webkit-font-smoothing: antialiased;
        font-variant-numeric: tabular-nums;
      }
      .shell { max-width: 1120px; margin: 0 auto; padding: 32px 24px 64px; }
      .masthead {
        padding-bottom: 24px;
        border-bottom: 1px solid var(--line);
        display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-end; gap: 16px;
      }
      .masthead h1 { margin: 0; font-size: 30px; font-weight: 700; letter-spacing: -0.025em; line-height: 1.15; }
      .masthead p { margin: 8px 0 0; font-size: 14.5px; color: var(--muted); max-width: 680px; line-height: 1.55; }
      .filter-bar { display: flex; flex-wrap: wrap; gap: 6px; }
      .pill {
        appearance: none; border: 1px solid var(--line); background: transparent; color: var(--muted);
        padding: 6px 12px; border-radius: 6px; font-size: 12.5px; font-weight: 500; cursor: pointer;
      }
      .pill:hover { color: var(--ink); border-color: var(--muted); }
      .pill[aria-pressed="true"] { background: var(--accent); color: var(--accent-ink); border-color: var(--accent); font-weight: 600; }
      .sec { padding: 30px 0; border-bottom: 1px solid var(--line); }
      .sec:last-of-type { border-bottom: none; }
      .sec-head { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: baseline; gap: 12px; margin-bottom: 16px; }
      .sec-head h2 { margin: 0; font-size: 18.5px; font-weight: 700; letter-spacing: -0.02em; }
      .sec-head p { margin: 4px 0 0; font-size: 13.5px; color: var(--muted); }
      .frame { background: var(--surface); border: 1px solid var(--line); border-radius: 8px; padding: 12px; overflow-x: auto; }
      .frame svg, .frame img { display: block; margin: 0 auto; max-width: 100%; height: auto; }
      .two-col { display: grid; grid-template-columns: repeat(auto-fit, minmax(340px, 1fr)); gap: 20px; align-items: start; }
      .code-block, .term-block {
        margin: 0; padding: 16px 18px; border-radius: 8px; border: 1px solid var(--line);
        background: var(--code-bg); color: var(--code-ink);
        font-family: 'SFMono-Regular', ui-monospace, Consolas, 'Liberation Mono', Menlo, monospace;
        font-size: 12px; line-height: 1.45; overflow-x: auto; white-space: pre;
      }
      .term-block { line-height: 1.26; }
      .meta { display: flex; flex-wrap: wrap; justify-content: space-between; gap: 10px; margin-top: 10px; font-size: 12px; color: var(--muted); }
      .btn {
        appearance: none; border: 1px solid var(--line); background: var(--surface); color: var(--ink);
        padding: 6px 12px; border-radius: 6px; font-size: 12.5px; font-weight: 600; cursor: pointer;
      }
      .btn:hover { border-color: var(--accent); color: var(--accent); }
      table.spark-tbl { width: 100%; border-collapse: collapse; font-size: 13.5px; }
      table.spark-tbl th { text-align: left; padding: 10px 12px; font-size: 11.5px; text-transform: uppercase; letter-spacing: 0.04em; color: var(--muted); border-bottom: 1px solid var(--line); }
      table.spark-tbl td { border-bottom: 1px solid var(--line); }
      table.spark-tbl tr:last-child td { border-bottom: none; }
      .hidden-sec { display: none; }
    </style>
  </head>
  <body>
    <main class="shell">
      <header class="masthead">
        <div>
          <h1>rbplot v0.2</h1>
          <p>Better-than-Matplotlib, agent-native, zero-dependency plotting for Ruby &amp; Rails. 43+ pure-Ruby plot types (Sankey, Treemap, Cohort Retention, Bullet, Fan Chart, ML ROC/PR/Confusion Matrix, FacetGrid), 6+1 backends (Adaptive dark/light SVG, 2&times; Retina PNG, PDF 1.4, Snapping/Brush Interactive HTML, Braille Terminal), stateful MCP server (<code>rbplot mcp</code>), surgical <code>fig.patch</code>, and CUSUM auto-storytelling.</p>
        </div>
        <div class="filter-bar" role="group" aria-label="Filter sections">
          <button type="button" class="pill" data-filter="all" aria-pressed="true">All</button>
          <button type="button" class="pill" data-filter="agent" aria-pressed="false">Agentic &amp; MCP</button>
          <button type="button" class="pill" data-filter="beyond" aria-pressed="false">Beyond Matplotlib</button>
          <button type="button" class="pill" data-filter="rails" aria-pressed="false">Rails &amp; SaaS</button>
          <button type="button" class="pill" data-filter="3d" aria-pressed="false">3D &amp; Scientific</button>
          <button type="button" class="pill" data-filter="stats" aria-pressed="false">Seaborn &amp; Stats</button>
          <button type="button" class="pill" data-filter="backends" aria-pressed="false">Backends &amp; Anim</button>
        </div>
      </header>

      <section class="sec" data-cat="agent">
        <div class="sec-head">
          <div>
            <h2>Agent-Native SOTA: Stateful MCP Refine, Auto-Storytelling &amp; Zero-Vision-Token QA</h2>
            <p>Install in one command with zero runtime deps. Give Claude Code, Cursor, Antigravity, or Rails AI copilots stateful 50-token edits (<code>rbplot_refine</code>), deterministic 15-check visual auditing, CUSUM changepoint storytelling, and live 2&times; Retina PNG rendering over stdio MCP.</p>
          </div>
        </div>
        <div class="two-col" style="margin-bottom:18px;">
          <pre class="code-block"># One-command install (zero C extensions, zero deps — Ruby 3.1–3.4+)
  bundle add rbplot --github pgtgrly/rbplot

  # Built-in Stateful MCP server (8 tools incl. rbplot_refine &amp; rbplot_diff)
  { "mcpServers": { "rbplot": { "command": "rbplot", "args": ["mcp"] } } }

  # Surgical Agent Refinement &amp; Auto-Storytelling
  fig = Rbplot.auto(rows, hue: :tier, theme: :adaptive)
  fig.patch([
    { op: :highlight_series, label: "Enterprise", color: "#2dd4bf" },
    { op: :annotate_insights },
    { op: :auto_fix }
  ])</pre>
          <pre class="code-block"># Live 15-Check Deterministic Critique (Zero Vision Tokens)
  #{agent_audit_md}

  # Auto-Generated WCAG &amp; Agent Readback (`fig.describe.alt_text`)
  "#{agent_desc_alt}"</pre>
        </div>
        <div class="frame">#{story_svg}</div>
      </section>

      <section class="sec" data-cat="beyond">
        <div class="sec-head">
          <div>
            <h2>Beyond Matplotlib: Sankey Flows, Squarified Treemaps, Cohort Retention &amp; Bullet Scorecards</h2>
            <p>Native pure-Ruby executive &amp; product visualizations that Matplotlib requires 4 external libraries to approximate.</p>
          </div>
        </div>
        <div class="frame" style="margin-bottom:18px;">#{exec1_svg}</div>
        <div class="frame">#{exec2_svg}</div>
      </section>

      <section class="sec" data-cat="beyond stats">
        <div class="sec-head">
          <div>
            <h2>AI / ML Diagnostics, Observability Percentile Fans &amp; Small Multiples (FacetGrid)</h2>
            <p>Exact trapezoidal <code>roc_curve</code>, normalized <code>confusion_matrix</code>, multi-quantile <code>fan_chart</code>, and shared-axis <code>Rbplot.facet</code>.</p>
          </div>
        </div>
        <div class="frame" style="margin-bottom:18px;">#{ml_svg}</div>
        <div class="frame" style="margin-bottom:18px;">#{fan_svg}</div>
        <div class="frame">#{facet_svg}</div>
      </section>

      <section class="sec" data-cat="rails">
        <div class="sec-head">
          <div>
            <h2>Editorial Defaults &amp; WCAG AA Theme Switcher</h2>
            <p>Monotone cubic splines, subtle area fade gradients, direct end-of-line series labels, and verified &ge; 4.5:1 contrast across every built-in theme.</p>
          </div>
          <div class="filter-bar">
            <button type="button" class="pill theme-btn" data-theme="impeccable" aria-pressed="true">Impeccable</button>
            <button type="button" class="pill theme-btn" data-theme="dark" aria-pressed="false">Dark</button>
            <button type="button" class="pill theme-btn" data-theme="publication" aria-pressed="false">Publication</button>
            <button type="button" class="pill theme-btn" data-theme="matplotlib" aria-pressed="false">Matplotlib</button>
          </div>
        </div>
        <div class="frame" id="theme-stage">#{theme_svgs[:impeccable]}</div>
        <template id="tpl-impeccable">#{theme_svgs[:impeccable]}</template>
        <template id="tpl-dark">#{theme_svgs[:dark]}</template>
        <template id="tpl-publication">#{theme_svgs[:publication]}</template>
        <template id="tpl-matplotlib">#{theme_svgs[:matplotlib]}</template>
      </section>

      <section class="sec" data-cat="rails">
        <div class="sec-head">
          <div>
            <h2>Rails &amp; SaaS Essentials: Waterfall, Funnel, Calendar Heatmap &amp; Sparklines</h2>
            <p>Drop-in helpers for Rails views, Turbo Frames, and admin tables accepting ActiveRecord/groupdate hashes directly.</p>
          </div>
        </div>
        <div class="frame" style="margin-bottom:18px;">#{saas_svg}</div>
        <div class="frame" style="margin-bottom:18px;">#{cal_svg}</div>
        <div class="two-col">
          <div class="frame">
            <table class="spark-tbl">
              <thead><tr><th>Service</th><th style="text-align:right;">p95</th><th style="text-align:right;">7d</th><th style="text-align:right;">Trend</th></tr></thead>
              <tbody>#{spark_table_rows}</tbody>
            </table>
          </div>
          <pre class="code-block">&lt;%# Rails ERB — Zero JS, Zero Runtime Deps %&gt;
  &lt;%= rbplot_sparkline @service.latencies, smooth: true %&gt;
  &lt;%= rbplot_waterfall_chart @mrr_bridge, yformatter: :currency %&gt;
  &lt;%= rbplot_calendar_heatmap Deploy.group_by_day(:created_at).count %&gt;
  &lt;%= rbplot_email_image_tag @kpi_fig, alt: "Weekly KPI" %&gt;

  # Rails Controller (streaming pure-Ruby PDF / PNG)
  send_rbplot_pdf(@fig, filename: "q4_report.pdf")
  send_rbplot_png(@fig, filename: "q4_report.png")</pre>
        </div>
      </section>

      <section class="sec" data-cat="3d">
        <div class="sec-head">
          <div>
            <h2>Pure-Ruby 3D Projection &amp; 2D Scientific Fields</h2>
            <p>Perspective 3D camera with Lambertian facet shading (<code>projection: :"3d"</code>), 4-triangle Marching Squares contours, and RK4 vector streamlines.</p>
          </div>
        </div>
        <div class="frame" style="margin-bottom:18px;">#{three_d_svg}</div>
        <div class="frame">#{scientific_svg}</div>
      </section>

      <section class="sec" data-cat="stats">
        <div class="sec-head">
          <div>
            <h2>Seaborn Statistical Grammar &amp; Polar Coordinates</h2>
            <p><code>Rbplot.jointplot</code> (OLS fit + marginal KDEs), overlapping <code>ridgeline</code> joyplots, and native <code>projection: :polar</code> radar charts.</p>
          </div>
        </div>
        <div class="two-col">
          <div class="frame">#{joint_svg}</div>
          <div style="display:flex;flex-direction:column;gap:18px;">
            <div class="frame">#{ridgeline_svg}</div>
            <div class="frame">#{polar_svg}</div>
          </div>
        </div>
      </section>

      <section class="sec" data-cat="backends">
        <div class="sec-head">
          <div>
            <h2>Zero-CDN Interactive HTML &amp; Pure-Ruby Animations (CSS SVG + GIF89a)</h2>
            <p>Hover for crosshairs or click legend entries on the interactive widget, and play or download the pure-Ruby LZW GIF89a animation.</p>
          </div>
          <button type="button" class="btn" id="dl-gif-btn">Download Pure-Ruby GIF89a (#{anim_gif.bytesize} bytes)</button>
        </div>
        <div class="two-col">
          <div class="frame">#{interactive_widget}</div>
          <div class="frame">#{anim_svg}</div>
        </div>
      </section>

      <section class="sec" data-cat="backends">
        <div class="sec-head">
          <div>
            <h2>One Figure, Six Backends — Anti-Aliased Vector-Font PNG, PDF 1.4 &amp; Braille Terminal</h2>
            <p>The exact same <code>Rbplot::Figure</code> exported with zero external binaries: ActionMailer-safe PNG, FlateDecode vector PDF 1.4, and <code>rails console</code> Braille art.</p>
          </div>
          <button type="button" class="btn" id="dl-pdf-btn">Download Pure-Ruby PDF 1.4 (#{pdf_bin.bytesize} bytes)</button>
        </div>
        <div class="two-col">
          <div>
            <div class="frame"><img src="#{proof_png_uri}" alt="Pure-Ruby RGBA PNG with anti-aliased vector typography" /></div>
            <div class="meta"><span><code>fig.to_png(native: false)</code> &mdash; #{png_bin.bytesize} bytes</span><span>Gmail / Outlook ready</span></div>
          </div>
          <div>
            <pre class="term-block">#{proof_term}</pre>
            <div class="meta"><span><code>fig.to_terminal(cols: 74, rows: 19)</code> &mdash; 2&times;4 Unicode Braille</span><span><code>rails console</code> ready</span></div>
          </div>
        </div>
      </section>
    </main>

    <script>
      (function () {
        var fBtns = document.querySelectorAll('[data-filter]');
        var secs = document.querySelectorAll('.sec[data-cat]');
        fBtns.forEach(function (btn) {
          btn.addEventListener('click', function () {
            var target = btn.getAttribute('data-filter');
            fBtns.forEach(function (b) { b.setAttribute('aria-pressed', b === btn ? 'true' : 'false'); });
            secs.forEach(function (s) {
              var cats = s.getAttribute('data-cat').split(' ');
              s.classList.toggle('hidden-sec', !(target === 'all' || cats.indexOf(target) !== -1));
            });
          });
        });

        var tBtns = document.querySelectorAll('.theme-btn');
        var stage = document.getElementById('theme-stage');
        tBtns.forEach(function (btn) {
          btn.addEventListener('click', function () {
            var tpl = document.getElementById('tpl-' + btn.getAttribute('data-theme'));
            if (!tpl) return;
            tBtns.forEach(function (b) { b.setAttribute('aria-pressed', b === btn ? 'true' : 'false'); });
            stage.innerHTML = tpl.innerHTML;
          });
        });

        function wireDownload(btnId, b64, mime, filename) {
          var btn = document.getElementById(btnId);
          if (!btn) return;
          btn.addEventListener('click', function () {
            var bin = atob(b64);
            var bytes = new Uint8Array(bin.length);
            for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
            var url = URL.createObjectURL(new Blob([bytes], { type: mime }));
            var a = document.createElement('a');
            a.href = url; a.download = filename; a.click();
            setTimeout(function () { URL.revokeObjectURL(url); }, 1000);
          });
        }
        wireDownload('dl-pdf-btn', "#{proof_pdf_b64}", 'application/pdf', 'rbplot_mrr_report.pdf');
        wireDownload('dl-gif-btn', "#{anim_gif_b64}", 'image/gif', 'rbplot_wave_animation.gif');
      })();
    </script>
  </body>
  </html>
HTML

File.write(target_path, html)
puts "Built #{target_path} (#{(html.bytesize / 1024.0).round(1)} KB)"
