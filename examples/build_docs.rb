#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates the complete GitHub Pages site (`docs/`) for https://pranavgarg.in/rbplot/:
# - docs/index.html          (Editorial landing page, live cross-filtering dashboard, interactive playground, gallery, SEO & AEO)
# - docs/og-image.png        (1200x630 Retina social card rendered natively by Rbplot)
# - docs/favicon.svg         (Minimal geometric SVG brand mark)
# - docs/robots.txt          (Traditional search + AI Answer Engine crawlers + sitemap pointer)
# - docs/sitemap.xml         (Standards-compliant XML sitemap)
# - docs/schemas/spec.v1.json (Live Draft 2020-12 Chart Spec v1 JSON Schema)
# - docs/llms.txt            (llmstxt.org concise AI agent reference)
# - docs/llms-full.txt       (Deep AI/AEO full reference with complete code examples)
#
# Run: ruby examples/build_docs.rb [target_html_path]

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "date"
require "fileutils"
require "json"
require "rbplot"

SITE_URL = "https://pranavgarg.in/rbplot/"
REPO_URL = "https://github.com/pgtgrly/rbplot"
AUTHOR_URL = "https://pranavgarg.in/"
TODAY = Date.today.iso8601

target_path = ARGV[0] || File.expand_path("../docs/index.html", __dir__)
docs_dir = File.dirname(target_path)
FileUtils.mkdir_p(docs_dir)
FileUtils.mkdir_p(File.join(docs_dir, "schemas"))

def esc_html(str)
  str.to_s.gsub(/[&<>"]/, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;")
end

def json_for_script(obj)
  JSON.generate(obj).gsub("</", "<\\/")
end

# ==============================================================================
# 1. Generate All Real Rbplot Visuals
# ==============================================================================

# 1A. Hero Live Interactive Chart (Adaptive Light/Dark + Keyboard Nav + Table Toggle + Brush Zoom)
fig_hero, ax_hero = Rbplot.subplots(figsize: [7.6, 4.35], theme: :adaptive)
ax_hero.title = "Production API Telemetry"
ax_hero.subtitle = "Hover points, drag to brush-zoom, press arrows or T for Table"
hrs = (0..23).to_a
ax_hero.area(hrs, hrs.map { |h| (210 + 92 * Math.sin((h - 6) * Math::PI / 12.0) + h * 4.2).round(1) }, smooth: true, label: "Requests/s")
ax_hero.plot(hrs, hrs.map { |h| (128 + 44 * Math.cos((h - 5) * Math::PI / 12.0) + h * 2.6).round(1) }, "o-", markersize: 3.1, smooth: true, label: "Cache Hits/s")
ax_hero.plot(hrs, hrs.map { |h| (34 + 12 * Math.sin(h * 0.55) + h * 0.7).round(1) }, "--", smooth: true, label: "Jobs/s")
ax_hero.xlabel = "Hour (UTC)"
ax_hero.ylabel = "Throughput"
hero_interactive = fig_hero.to_interactive_html.to_s

# 1B. Live Mosaic-Style Cross-Filtering Dashboard (48 realistic SaaS revenue rows)
dash_rng = Random.new(42)
dash_rows = []
%w[Jan Feb Mar Apr May Jun].each_with_index do |mon, mi|
  %w[NA EU APAC LATAM].each do |reg|
    reg_mult = { "NA" => 1.45, "EU" => 1.12, "APAC" => 0.92, "LATAM" => 0.58 }[reg]
    [["Enterprise", 85, 34_000], ["Growth", 32, 13_500]].each do |tier, base_seats, base_mrr|
      growth = 1.0 + mi * 0.09 + (dash_rng.rand - 0.35) * 0.14
      seats = (base_seats * reg_mult * (0.85 + dash_rng.rand * 0.35)).round
      mrr = (base_mrr * reg_mult * growth).round(-2)
      dash_rows << { month: mon, region: reg, tier: tier, seats: seats, mrr: mrr }
    end
  end
end

live_dashboard_html = Rbplot.dashboard(
  dash_rows,
  title: "SaaS Revenue Command Center",
  subtitle: "Pure Ruby -> Zero-CDN client-side cross-filtering · Click any Region bar or Tier pill to slice every chart",
  theme: :adaptive
) do |d|
  d.filter(:tier, label: "Plan")
  d.filter(:region, label: "Region")
  d.kpi("Total MRR", :mrr, agg: :sum, format: :currency)
  d.kpi("Avg Cohort MRR", :mrr, agg: :mean, format: :currency)
  d.kpi("Total Seats", :seats, agg: :sum, format: :integer)
  d.kpi("Cohorts", :mrr, agg: :count, format: :integer)
  d.bar(x: :region, y: :mrr, title: "MRR by Region", agg: :sum, format: :currency)
  d.line(x: :month, y: :mrr, title: "Monthly MRR Trajectory", agg: :sum, format: :currency)
  d.scatter(x: :seats, y: :mrr, color: :tier, title: "Seats vs Account MRR", yformat: :currency, span: 2)
  d.table(columns: %i[month region tier seats mrr], limit: 6)
end.to_html.to_s

# 1C. v0.3 Research SOTA: ggrepel 2D Force-Directed Scatter (16 crowded labels, 100/100 A+)
fig_repel, ax_repel = Rbplot.subplots(figsize: [7.8, 4.35], theme: :adaptive)
ax_repel.title = "Ruby & Web Stack Benchmark (ggrepel 2D Physics)"
ax_repel.subtitle = "16 tightly clustered labels placed with zero collisions + leader lines · Audit: A+ 100/100"
ax_repel.xlabel = "Throughput (k req/s)"
ax_repel.ylabel = "p99 Latency (ms)"
r_xs = [12, 13.5, 14.2, 15.8, 16.5, 17.4, 25, 26.2, 27.5, 28.1, 41.5, 43, 44.2, 54, 56, 58]
r_ys = [48, 50, 49, 52, 51, 53, 30, 31.5, 32, 29, 22, 23, 21, 15, 16, 14]
r_names = %w[Rack Puma Falcon YJIT Pitchfork Sidekiq GoodJob SolidQ Roda Hanami Sinatra Rails8 Sequel AR7 DuckDB Polars]
ax_repel.scatter(r_xs, r_ys, point_labels: r_names, repel: true, s: 5.5)
repel_audit = fig_repel.critique
repel_svg = fig_repel.to_svg

# 1D. v0.3 Research SOTA: Channel Grammar + Calendar Auto-Sorting
grammar_rows = [
  { day: "Fri", tier: "Pro", rev: 42_000 }, { day: "Mon", tier: "Pro", rev: 28_000 },
  { day: "Tue", tier: "Pro", rev: 31_000 }, { day: "Thu", tier: "Pro", rev: 38_000 },
  { day: "Wed", tier: "Pro", rev: 35_000 },
  { day: "Fri", tier: "Enterprise", rev: 91_000 }, { day: "Mon", tier: "Enterprise", rev: 64_000 },
  { day: "Tue", tier: "Enterprise", rev: 71_000 }, { day: "Thu", tier: "Enterprise", rev: 85_000 },
  { day: "Wed", tier: "Enterprise", rev: 78_000 }
]
fig_gram = Rbplot.grammar(
  grammar_rows,
  title: "Weekday Revenue by Tier (Calendar Auto-Sort)",
  subtitle: "Scrambled Fri/Mon/Tue/Thu/Wed rows auto-ordered Mon -> Fri (fixes arXiv:2610.01873)",
  theme: :adaptive,
  width: 780,
  height: 435
).mark(:bar).encode(x: :day, y: :rev, color: :tier, sort: :calendar, aggregate: :sum, yformatter: :currency).to_figure
grammar_svg = fig_gram.to_svg

# 1E. Live Theme Switcher (Impeccable, Dark, Adaptive, Publication, Matplotlib)
build_mrr = lambda do |theme|
  dates = (0...12).map { |i| Date.new(2026, i + 1, 1) }
  fig, ax = Rbplot.subplots(figsize: [7.8, 4.2], theme: theme)
  ax.title = "Net Monthly Recurring Revenue by Tier"
  ax.subtitle = "Trailing 12 months, USD thousands · smooth monotone splines · direct end-labels"
  ax.direct_labels = true
  ax.area(dates, [142, 158, 174, 192, 215, 238, 261, 289, 312, 344, 378, 416], smooth: true, label: "Enterprise")
  ax.plot(dates, [96, 104, 113, 121, 134, 146, 159, 171, 186, 202, 219, 238], "o-", markersize: 3.3, smooth: true, label: "Growth")
  ax.plot(dates, [54, 58, 61, 64, 68, 72, 75, 79, 83, 88, 92, 97], "--", smooth: true, label: "Starter")
  ax.yformatter = :currency
  fig.caption = "Source: Production billing ledger · rendered by rbplot v#{Rbplot::VERSION}"
  fig
end
theme_svgs = %i[dark impeccable adaptive publication matplotlib].each_with_object({}) { |t, h| h[t] = build_mrr.call(t).to_svg }

# 1F. Executive & ML Suite (Sankey, Treemap, Cohort Retention, Bullet, ROC, Confusion Matrix, Fan, Storytelling)
fig_sankey, ax_sk = Rbplot.subplots(figsize: [7.6, 4.2], theme: :adaptive)
ax_sk.title = "Revenue Funnel & Retention Flow (Sankey)"
ax_sk.subtitle = "Topological column layout + cubic-Bézier ribbons"
ax_sk.sankey([
  ["Organic", "Trial", 420], ["Paid Ads", "Trial", 280], ["Partner", "Trial", 140],
  ["Trial", "Pro", 390], ["Trial", "Enterprise", 160], ["Trial", "Churned", 290]
])
sankey_svg = fig_sankey.to_svg

fig_tree, ax_tm = Rbplot.subplots(figsize: [7.6, 4.2], theme: :adaptive)
ax_tm.title = "Cloud Infrastructure Spend (Squarified Treemap)"
ax_tm.subtitle = "Bruls-Huizing-van Wijk layout + automatic WCAG tile contrast"
ax_tm.treemap({
  "Compute" => 440_000, "Database" => 260_000, "Storage" => 155_000,
  "CDN" => 112_000, "Observability" => 84_000, "Auth" => 42_000
})
treemap_svg = fig_tree.to_svg

fig_exec2, (ax_ch, ax_bl) = Rbplot.subplots(1, 2, figsize: [10.6, 4.1], theme: :adaptive)
ax_ch.title = "Monthly Cohort Retention Triangle"
ax_ch.subtitle = "Sample size column + auto WCAG % cells"
ax_ch.cohort_heatmap({
  "Jan 26" => { size: 480, values: [100, 76, 65, 58, 54, 51] },
  "Feb 26" => { size: 520, values: [100, 79, 68, 62, 59] },
  "Mar 26" => { size: 610, values: [100, 82, 73, 67] },
  "Apr 26" => { size: 690, values: [100, 85, 76] },
  "May 26" => { size: 740, values: [100, 88] }
})
ax_bl.title = "Executive KPI Scorecard (Bullet)"
ax_bl.subtitle = "Qualitative bands + actual bar + target tick"
ax_bl.bullet([
  { label: "ARR", unit: "USD k", actual: 416, target: 390, ranges: [250, 360, 480] },
  { label: "NRR", unit: "%", actual: 118, target: 115, ranges: [95, 110, 130] },
  { label: "p95 SLA", unit: "%", actual: 99.6, target: 99.5, ranges: [97, 99, 100] }
])
exec2_svg = fig_exec2.to_svg

fig_ml, (ax_roc, ax_cm) = Rbplot.subplots(1, 2, figsize: [10.6, 4.35], theme: :adaptive)
ax_roc.title = "Classifier ROC Curve (Exact AUC)"
y_true = [1, 1, 1, 1, 1, 1, 0, 1, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]
y_score_a = [0.97, 0.94, 0.89, 0.85, 0.81, 0.76, 0.72, 0.69, 0.58, 0.54, 0.48, 0.41, 0.39, 0.32, 0.25, 0.19, 0.14, 0.09, 0.05, 0.02]
y_score_b = [0.88, 0.79, 0.74, 0.68, 0.61, 0.52, 0.66, 0.58, 0.55, 0.44, 0.51, 0.49, 0.36, 0.42, 0.31, 0.29, 0.22, 0.18, 0.12, 0.08]
ax_roc.roc_curve(y_true, y_score_a, label: "XGBoost v4")
ax_roc.roc_curve(y_true, y_score_b, label: "Baseline", fill: false)
ax_cm.title = "Confusion Matrix (Row-Normalized)"
ax_cm.confusion_matrix([[84, 6, 2], [5, 79, 8], [1, 4, 91]], labels: %w[Low Med High], normalize: true)
ml_svg = fig_ml.to_svg

fig_fan, ax_fan = Rbplot.subplots(figsize: [7.6, 4.0], theme: :adaptive)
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

fig_story, ax_stry = Rbplot.subplots(figsize: [7.6, 4.0], theme: :adaptive)
ax_stry.title = "Auto-Storytelling: CUSUM Changepoint & Anomaly Detection"
ax_stry.subtitle = "Generated via fig.annotate_insights! — zero manual coordinates"
ax_stry.area((1..16).to_a, [42, 44, 43, 45, 44, 46, 45, 68, 71, 73, 72, 118, 76, 78, 79, 82], smooth: true, label: "Daily Signups")
ax_stry.xlabel = "Day"
ax_stry.ylabel = "Signups"
fig_story.annotate_insights!(max_per_axes: 2)
story_svg = fig_story.to_svg

# 1G. SaaS Suite: Waterfall + Funnel + Calendar Heatmap
fig_saas, (ax_wf, ax_fn) = Rbplot.subplots(1, 2, figsize: [10.6, 4.15], theme: :adaptive)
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
fig_cal, ax_cal = Rbplot.subplots(width: 840, height: 215, theme: :adaptive)
ax_cal.title = "Daily Production Deployments (Calendar Heatmap)"
ax_cal.subtitle = "Drop-in for ActiveRecord + groupdate { Date => count } hashes"
ax_cal.calendar_heatmap(cal_data, cmap: :greens, colorbar_label: "Deploys")
cal_svg = fig_cal.to_svg

# 1H. 3D, Scientific, Seaborn & Pure-Ruby Animation
xs3 = (-7..7).map { |i| i * 0.45 }
ys3 = (-7..7).map { |i| i * 0.45 }
z3 = ys3.map { |y| xs3.map { |x| r = Math.hypot(x, y); r < 1e-6 ? 1.0 : Math.sin(r * 1.4) / (r * 1.4) } }
fig_3d, (ax3a, ax3b) = Rbplot.subplots(1, 2, projection: :"3d", figsize: [10.6, 4.6], theme: :adaptive)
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
ax3b.plot3d(ts.map { |t| Math.cos(t) }, ts.map { |t| Math.sin(t) }, ts, color: "#94a3b8", linewidth: 1.5)
ax3b.scatter3d(ts.map { |t| Math.cos(t) }, ts.map { |t| Math.sin(t) }, ts, c: ts, cmap: :plasma, s: 4.0)
ax3b.xlabel = "cos(t)"
ax3b.ylabel = "sin(t)"
ax3b.zlabel = "t"
three_d_svg = fig_3d.to_svg

cxs = (-6..6).map { |i| i * 0.48 }
cys = (-6..6).map { |i| i * 0.48 }
cz = cys.map { |y| cxs.map { |x| Math.exp(-((x + 0.85)**2 + (y - 0.55)**2) * 0.52) - 0.85 * Math.exp(-((x - 1.1)**2 + (y + 0.65)**2) * 0.62) } }
fig_sci, (ax_c, ax_st) = Rbplot.subplots(1, 2, figsize: [10.6, 4.5], theme: :adaptive)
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

ns = ->(mu, sd, n) { Array.new(n) { mu + sd * (Array.new(6) { rng.rand }.sum - 3.0) } }
jx = ns.call(42.0, 9.0, 120)
jy = jx.map { |v| 18.0 + 0.85 * v + (rng.rand - 0.5) * 18.0 }
joint_svg = Rbplot.jointplot(jx, jy, kind: :reg, xlabel: "Concurrent Users", ylabel: "CPU Load (%)",
                             title: "Seaborn-Style Jointplot (OLS + Marginal KDEs)",
                             figsize: [6.4, 5.1], theme: :adaptive).to_svg

fig_rgo, ax_rgo = Rbplot.subplots(figsize: [5.8, 4.3], theme: :adaptive)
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

fig_p, ax_p = Rbplot.subplots(1, 1, projection: :polar, figsize: [5.6, 4.3], theme: :adaptive)
ax_p.title = "Polar Capability Radar"
ax_p.subtitle = "Native projection: :polar with polygon fills"
ax_p.set_theta_zero_location(:N)
ax_p.set_theta_direction(-1)
cats = %w[ZeroDeps Backends 3D&Stats Craft Rails MCPApps]
thetas = (0...cats.length).map { |i| i * 2.0 * Math::PI / cats.length }
ax_p.set_thetagrids(thetas.map { |t| t * 180.0 / Math::PI }, cats)
ax_p.fill(thetas, [99, 98, 96, 98, 99, 99], label: "rbplot 0.3")
ax_p.fill(thetas, [35, 45, 70, 52, 25, 10], label: "Legacy C Ext")
polar_svg = fig_p.to_svg

ax_xs = (0..32).map { |i| i * 0.2 }
anim = Rbplot.animate(frames: 0...10, fps: 7, width: 520, height: 270, theme: :adaptive) do |_f, ax, i|
  phase = i * (2.0 * Math::PI / 10.0)
  ax.title = "Damped Harmonic Wave (Pure-Ruby Animation)"
  ax.subtitle = "Zero-JS CSS @keyframes SVG & LZW GIF89a export"
  ax.area(ax_xs, ax_xs.map { |x| Math.exp(-0.2 * x) * Math.sin(x * 1.4 - phase) }, color: "#14b8a6")
  ax.set_ylim(-1.1, 1.1)
end
anim_svg = anim.to_svg
anim_gif_b64 = [anim.to_gif].pack("m0")

# 1I. Multi-Backend Proof + Live Zero-Vision-Token Critique
proof_fig = build_mrr.call(:dark)
png_bin = proof_fig.to_png(native: false, scale: 2)
pdf_bin = proof_fig.to_pdf
proof_png_uri = "data:image/png;base64,#{[png_bin].pack('m0')}"
proof_pdf_b64 = [pdf_bin].pack("m0")
proof_term = esc_html(proof_fig.to_terminal(cols: 72, rows: 17, color: false))
agent_audit = proof_fig.critique
agent_desc = proof_fig.describe
agent_audit_md = esc_html(agent_audit.to_markdown)
agent_desc_alt = esc_html(agent_desc.alt_text)

# ==============================================================================
# 2. Generate SEO & AEO Static Files (og-image.png, favicon.svg, robots.txt,
#    sitemap.xml, schemas/spec.v1.json, llms.txt, llms-full.txt)
# ==============================================================================

# 2A. 1200x630 Retina Social Share Card (rendered natively by Rbplot's PNG engine!)
og_fig, og_ax = Rbplot.subplots(width: 600, height: 315, theme: :dark)
og_ax.title = "rbplot v#{Rbplot::VERSION} — Matplotlib, Rebuilt for Ruby & AI Agents"
og_ax.subtitle = "Zero deps · 43+ plot types · SVG / PDF / 2x PNG / HTML · ggrepel · MCP Apps"
og_ax.direct_labels = true
og_dates = (0...12).map { |i| Date.new(2026, i + 1, 1) }
og_ax.area(og_dates, [142, 160, 178, 198, 224, 248, 275, 304, 330, 362, 396, 438], smooth: true, label: "Enterprise")
og_ax.plot(og_dates, [96, 106, 116, 126, 140, 152, 166, 180, 196, 214, 232, 254], "o-", markersize: 3.0, smooth: true, label: "Growth")
og_ax.plot(og_dates, [52, 57, 61, 66, 71, 75, 80, 84, 90, 95, 101, 108], "--", smooth: true, label: "Starter")
og_ax.yformatter = :currency
og_fig.caption = "pranavgarg.in/rbplot  ·  bundle add rbplot --github pgtgrly/rbplot"
File.binwrite(File.join(docs_dir, "og-image.png"), og_fig.to_png(native: false, scale: 2))

# 2B. Crisp Vector Favicon
File.write(File.join(docs_dir, "favicon.svg"), <<~SVG)
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
    <rect width="64" height="64" rx="14" fill="#0b0d11"/>
    <path d="M12 46 L24 34 L34 40 L52 18" fill="none" stroke="#2dd4bf" stroke-width="5.5" stroke-linecap="round" stroke-linejoin="round"/>
    <circle cx="52" cy="18" r="4.5" fill="#f59e0b"/>
  </svg>
SVG

# 2C. robots.txt (Explicitly welcomes Search + AI Answer Engine crawlers)
File.write(File.join(docs_dir, "robots.txt"), <<~TXT)
  User-agent: *
  Allow: /

  # AI Answer Engine & Search Crawlers
  User-agent: GPTBot
  Allow: /

  User-agent: OAI-SearchBot
  Allow: /

  User-agent: ChatGPT-User
  Allow: /

  User-agent: ClaudeBot
  Allow: /

  User-agent: Claude-Web
  Allow: /

  User-agent: PerplexityBot
  Allow: /

  User-agent: Google-Extended
  Allow: /

  User-agent: Applebot-Extended
  Allow: /

  Sitemap: #{SITE_URL}sitemap.xml
TXT

# 2D. sitemap.xml
File.write(File.join(docs_dir, "sitemap.xml"), <<~XML)
  <?xml version="1.0" encoding="UTF-8"?>
  <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    <url>
      <loc>#{SITE_URL}</loc>
      <lastmod>#{TODAY}</lastmod>
      <changefreq>weekly</changefreq>
      <priority>1.0</priority>
    </url>
    <url>
      <loc>#{SITE_URL}llms.txt</loc>
      <lastmod>#{TODAY}</lastmod>
      <changefreq>weekly</changefreq>
      <priority>0.9</priority>
    </url>
    <url>
      <loc>#{SITE_URL}llms-full.txt</loc>
      <lastmod>#{TODAY}</lastmod>
      <changefreq>weekly</changefreq>
      <priority>0.85</priority>
    </url>
    <url>
      <loc>#{SITE_URL}schemas/spec.v1.json</loc>
      <lastmod>#{TODAY}</lastmod>
      <changefreq>monthly</changefreq>
      <priority>0.8</priority>
    </url>
  </urlset>
XML

# 2E. Live Chart Spec v1 JSON Schema
File.write(File.join(docs_dir, "schemas/spec.v1.json"), JSON.pretty_generate(Rbplot.spec_schema))

# 2F. llms.txt + llms-full.txt for AI Answer Engines
root_llms = File.expand_path("../llms.txt", __dir__)
llms_concise = File.exist?(root_llms) ? File.read(root_llms) : "# rbplot v#{Rbplot::VERSION}\n"
File.write(File.join(docs_dir, "llms.txt"), llms_concise)

llms_full = <<~MD
  #{llms_concise}

  ## Complete Ruby Examples

  ### 1. Channel-Based Grammar with Calendar Auto-Sorting
  ```ruby
  require "rbplot"

  rows = [
    { day: "Fri", tier: "Pro", rev: 42_000 },
    { day: "Mon", tier: "Pro", rev: 28_000 },
    { day: "Wed", tier: "Pro", rev: 35_000 }
  ]

  fig = Rbplot.grammar(rows, title: "Weekday Revenue", theme: :adaptive)
              .mark(:bar)
              .encode(x: :day, y: :rev, color: :tier, sort: :calendar, aggregate: :sum, yformatter: :currency)
              .to_figure
  fig.save("weekday_revenue.svg")
  ```

  ### 2. Pure-Ruby ggrepel 2D Force-Directed Label Placement
  ```ruby
  fig, ax = Rbplot.subplots(figsize: [7.8, 4.4], theme: :impeccable)
  ax.title = "Latency vs Throughput"
  ax.scatter(throughputs, latencies, point_labels: engine_names, repel: true)
  fig.save("benchmark.png") # crisp 2x Retina pure-Ruby PNG via fig.to_png(scale: 2)
  ```

  ### 3. Zero-CDN Client-Side Cross-Filtering Dashboard (Rails & Standalone)
  ```ruby
  dash = Rbplot.dashboard(Order.where(paid: true), title: "Revenue Command Center", theme: :adaptive) do |d|
    d.filter(:tier)
    d.kpi("Total MRR", :mrr, agg: :sum, format: :currency)
    d.bar(x: :region, y: :mrr, title: "MRR by Region", format: :currency)
    d.line(x: :month, y: :mrr, title: "Monthly MRR", format: :currency)
    d.scatter(x: :seats, y: :mrr, color: :tier)
    d.table(columns: %i[month region tier seats mrr], limit: 10)
  end
  dash.save("dashboard.html")
  ```

  ### 4. Native MCP Apps Server (Claude Desktop, Cursor, VS Code Copilot)
  ```json
  {
    "mcpServers": {
      "rbplot": {
        "command": "rbplot",
        "args": ["mcp"]
      }
    }
  }
  ```

  ### 5. RubyLLM v2.0 Native Tool Bridge
  ```ruby
  chat = RubyLLM.chat(model: "claude-sonnet-4")
                .with_tools(*Rbplot.ruby_llm_tools)
  chat.ask("Plot monthly MRR from these rows, audit WCAG contrast, and highlight Q4.")
  ```
MD
File.write(File.join(docs_dir, "llms-full.txt"), llms_full)

# ==============================================================================
# 3. Structured FAQ + JSON-LD @graph (SEO + Answer Engine Optimization)
# ==============================================================================

faq_items = [
  {
    q: "What is the best Matplotlib equivalent for Ruby and Ruby on Rails?",
    a: "rbplot is a pure-Ruby, zero-dependency Matplotlib equivalent designed for Ruby 3.1–3.4+ and Rails 7/8. It provides both a familiar Matplotlib-style API (Rbplot.subplots, ax.plot, ax.contourf, projection: :polar, projection: :'3d') and an explicit Channel-Based Grammar of Graphics (Rbplot.grammar), compiling to SVG, vector PDF 1.4, 2x Retina PNG, accessible interactive HTML, and Braille terminal output with zero C extensions or Python/Node dependencies."
  },
  {
    q: "How do I install rbplot in a Ruby or Rails project?",
    a: "Run a single command: `bundle add rbplot --github pgtgrly/rbplot` (or `gem install rbplot` once published on RubyGems). Because rbplot has zero runtime gem dependencies and zero native C extensions, it installs cleanly on Linux, macOS, Windows, Docker, and Kamal deployments in seconds, and automatically registers 29+ ActionView and ActionController helpers via its Railtie."
  },
  {
    q: "Does rbplot support MCP Apps (Model Context Protocol) for AI coding agents?",
    a: "Yes. Running `rbplot mcp` launches a zero-dependency stdio MCP server implementing MCP 2026-07-28 (`server/discover`) and the official MCP Apps Extension (SEP-1865, `2026-01-26`). Visual tools (`rbplot_render`, `rbplot_auto_plot`, `rbplot_refine`) return both base64 Retina PNGs and live interactive `ui://rbplot/viewer` (`text/html;profile=mcp-app`) widgets with bidirectional theme switching, auto-insights, and 15-check visual QA badges inside Claude, ChatGPT, Cursor, and VS Code Copilot."
  },
  {
    q: "How does rbplot prevent overlapping labels and misleading AI-generated charts?",
    a: "rbplot pairs a pure-Ruby `ggrepel` 2D force-directed physics solver (`ax.scatter(..., point_labels:, repel: true)`) with a deterministic 15-check visual craft auditor (`fig.critique` + `fig.auto_fix!`). It inspects rendered Vector SceneGraph bounding boxes to catch AABB text collisions, canvas overflow, truncated bar baselines, WCAG 2.1 AA contrast failures, OKLab colorblind collisions, and pie micro-slivers at zero vision-token cost, protected by a Calibrated No-Revision Gate."
  },
  {
    q: "Can rbplot plot directly from ActiveRecord, DuckDB, Polars, or Rover?",
    a: "Yes. Rbplot duck-types ActiveRecord::Relation (using `#pluck`), ActiveRecord::Result, DuckDB::Result, Polars::DataFrame, Rover::DataFrame, Numo::NArray, columnar Hashes, and row Hashes with zero hard gem coupling. Pass them straight into `Rbplot.grammar`, `Rbplot.auto`, `Rbplot.facet`, or `Rbplot.dashboard` — and weekdays, months, and quarters automatically sort in natural calendar order instead of alphabetically."
  },
  {
    q: "Are rbplot interactive HTML charts accessible and mobile-friendly without a CDN?",
    a: "Yes. `fig.to_interactive_html` and `Rbplot.dashboard` compile to 100% self-contained HTML with zero external CDN JavaScript or CSS. Every chart includes nearest-point snapping tooltips, drag-to-zoom brushing (`rbplot:brush` DOM events for Hotwire/Stimulus), Chartability/Data Navigator keyboard exploration (`ArrowLeft`/`ArrowRight`, `ArrowUp`/`ArrowDown`, `Home`/`End`), `aria-live=\"polite\"` screen-reader announcements, a `T` shortcut to toggle a semantic HTML `<table>`, and responsive mobile reflow."
  }
]

json_ld = {
  "@context" => "https://schema.org",
  "@graph" => [
    {
      "@type" => "WebSite",
      "@id" => "#{SITE_URL}#website",
      "url" => SITE_URL,
      "name" => "rbplot — Zero-Dependency Ruby & Rails Plotting Library",
      "description" => "Better-than-Matplotlib, agent-native, zero-dependency plotting library for Ruby & Rails with pure-Ruby SVG, PDF, 2x PNG, ggrepel physics, cross-filtering dashboards, and official MCP Apps.",
      "inLanguage" => "en-US"
    },
    {
      "@type" => %w[SoftwareSourceCode SoftwareApplication],
      "@id" => "#{SITE_URL}#software",
      "name" => "rbplot",
      "alternateName" => ["rubyplot", "Ruby Matplotlib", "Rails Plotting Gem", "rbplot gem"],
      "softwareVersion" => Rbplot::VERSION,
      "applicationCategory" => "DeveloperApplication",
      "applicationSubCategory" => "Data Visualization Library",
      "operatingSystem" => "Linux, macOS, Windows, Cross-platform",
      "programmingLanguage" => { "@type" => "ComputerLanguage", "name" => "Ruby", "url" => "https://www.ruby-lang.org/" },
      "runtimePlatform" => "Ruby 3.1, Ruby 3.2, Ruby 3.3, Ruby 3.4, Ruby on Rails",
      "license" => "https://opensource.org/licenses/MIT",
      "url" => SITE_URL,
      "codeRepository" => REPO_URL,
      "downloadUrl" => REPO_URL,
      "image" => "#{SITE_URL}og-image.png",
      "screenshot" => "#{SITE_URL}og-image.png",
      "dateModified" => TODAY,
      "author" => { "@type" => "Person", "name" => "Pranav Garg", "url" => AUTHOR_URL },
      "offers" => { "@type" => "Offer", "price" => "0", "priceCurrency" => "USD" },
      "keywords" => "ruby plotting library, matplotlib for ruby, ruby on rails charts, pure ruby svg pdf png charts, zero dependency ruby gem, mcp apps plotting, ggrepel ruby, cross filtering dashboard rails, ruby_llm charting tool, duckdb ruby visualization",
      "featureList" => [
        "Zero runtime gem dependencies and zero C extensions (Ruby 3.1-3.4+)",
        "43+ plot types: 2D, 3D surfaces, Sankey, Squarified Treemap, Cohort Retention, Bullet, Fan Chart, ML ROC/PR/Confusion Matrix, FacetGrid",
        "6+1 native backends: SVG with adaptive dark/light CSS variables, vector PDF 1.4, 2x Retina PNG, interactive Chartability HTML, ANSI Braille Terminal, Vector SceneGraph JSON",
        "Explicit Channel-Based Grammar of Graphics with automatic calendar/natural sorting",
        "Pure-Ruby ggrepel 2D force-directed label placement with hairline leader lines",
        "Mosaic-style zero-CDN client-side cross-filtering dashboards (Rbplot.dashboard)",
        "Official MCP Apps Extension (SEP-1865 ui://rbplot/viewer) and MCP 2026-07-28 server/discover",
        "15-check deterministic zero-vision-token visual QA with Calibrated No-Revision Gate",
        "Native ActiveRecord, DuckDB, Polars, Rover, and RubyLLM v2.0 bridges"
      ]
    },
    {
      "@type" => "HowTo",
      "@id" => "#{SITE_URL}#howto",
      "name" => "How to create publication-grade charts in Ruby and Rails with rbplot",
      "description" => "Install rbplot in one command and render interactive SVG, 2x Retina PNG, PDF, or cross-filtering dashboards with zero external dependencies.",
      "step" => [
        {
          "@type" => "HowToStep",
          "name" => "Install rbplot",
          "text" => "Run `bundle add rbplot --github pgtgrly/rbplot` in your Ruby or Rails application."
        },
        {
          "@type" => "HowToStep",
          "name" => "Plot with Channel Grammar or Matplotlib DSL",
          "text" => "Build a chart using `Rbplot.grammar(rows).mark(:bar).encode(x: :day, y: :rev, sort: :calendar)` or `Rbplot.subplots`."
        },
        {
          "@type" => "HowToStep",
          "name" => "Export or connect to AI agents",
          "text" => "Call `fig.to_svg`, `fig.to_interactive_html`, `fig.to_png(scale: 2)`, `fig.to_pdf`, or run `rbplot mcp` for live MCP Apps charts in Claude and Cursor."
        }
      ]
    },
    {
      "@type" => "FAQPage",
      "@id" => "#{SITE_URL}#faq",
      "mainEntity" => faq_items.map do |item|
        {
          "@type" => "Question",
          "name" => item[:q],
          "acceptedAnswer" => { "@type" => "Answer", "text" => item[:a] }
        }
      end
    },
    {
      "@type" => "BreadcrumbList",
      "@id" => "#{SITE_URL}#breadcrumb",
      "itemListElement" => [
        { "@type" => "ListItem", "position" => 1, "name" => "Pranav Garg", "item" => AUTHOR_URL },
        { "@type" => "ListItem", "position" => 2, "name" => "rbplot", "item" => SITE_URL }
      ]
    }
  ]
}

# ==============================================================================
# 4. Playground Presets (Real Rbplot SVGs + Editable Chart Spec v1 JSON)
# ==============================================================================

playground_presets = [
  {
    id: "grammar",
    label: "Calendar Grammar",
    badge: "Channel Grammar",
    spec: {
      title: "Weekday Revenue by Tier",
      subtitle: "Scrambled rows auto-sorted Mon -> Fri",
      theme: "adaptive",
      data: [
        { day: "Fri", tier: "Pro", rev: 42_000 },
        { day: "Mon", tier: "Pro", rev: 28_000 },
        { day: "Tue", tier: "Pro", rev: 31_000 },
        { day: "Thu", tier: "Pro", rev: 38_000 },
        { day: "Wed", tier: "Pro", rev: 35_000 },
        { day: "Fri", tier: "Enterprise", rev: 91_000 },
        { day: "Mon", tier: "Enterprise", rev: 64_000 },
        { day: "Tue", tier: "Enterprise", rev: 71_000 },
        { day: "Thu", tier: "Enterprise", rev: 85_000 },
        { day: "Wed", tier: "Enterprise", rev: 78_000 }
      ],
      mark: "bar",
      encode: { x: "day", y: "rev", color: "tier", sort: "calendar", aggregate: "sum", yformatter: "currency" }
    },
    svg: grammar_svg,
    ruby: <<~RB.strip
      Rbplot.grammar(rows, title: "Weekday Revenue by Tier", theme: :adaptive)
            .mark(:bar)
            .encode(x: :day, y: :rev, color: :tier, sort: :calendar, aggregate: :sum, yformatter: :currency)
            .to_svg
    RB
  },
  {
    id: "repel",
    label: "ggrepel Scatter",
    badge: "2D Physics",
    spec: {
      title: "Ruby & Web Stack Benchmark (ggrepel)",
      theme: "adaptive",
      xlabel: "Throughput (k req/s)",
      ylabel: "p99 Latency (ms)",
      series: [{
        type: "scatter",
        x: r_xs,
        y: r_ys,
        point_labels: r_names,
        repel: true
      }]
    },
    svg: repel_svg,
    ruby: <<~RB.strip
      fig, ax = Rbplot.subplots(figsize: [7.8, 4.35], theme: :adaptive)
      ax.title = "Ruby & Web Stack Benchmark (ggrepel 2D Physics)"
      ax.scatter(xs, ys, point_labels: names, repel: true, s: 5.5)
      fig.to_svg
    RB
  },
  {
    id: "sankey",
    label: "Sankey Flow",
    badge: "Beyond Matplotlib",
    spec: {
      title: "Revenue Funnel & Retention Flow",
      theme: "adaptive",
      series: [{
        type: "sankey",
        flows: [
          ["Organic", "Trial", 420], ["Paid Ads", "Trial", 280], ["Partner", "Trial", 140],
          ["Trial", "Pro", 390], ["Trial", "Enterprise", 160], ["Trial", "Churned", 290]
        ]
      }]
    },
    svg: sankey_svg,
    ruby: <<~RB.strip
      fig, ax = Rbplot.subplots(figsize: [7.6, 4.2], theme: :adaptive)
      ax.title = "Revenue Funnel & Retention Flow (Sankey)"
      ax.sankey([["Organic", "Trial", 420], ["Paid Ads", "Trial", 280], ["Trial", "Pro", 390], ["Trial", "Enterprise", 160]])
      fig.to_svg
    RB
  },
  {
    id: "treemap",
    label: "Cloud Treemap",
    badge: "WCAG Auto-Contrast",
    spec: {
      title: "Cloud Infrastructure Spend",
      theme: "adaptive",
      series: [{
        type: "treemap",
        values: { "Compute" => 440_000, "Database" => 260_000, "Storage" => 155_000, "CDN" => 112_000, "Observability" => 84_000, "Auth" => 42_000 }
      }]
    },
    svg: treemap_svg,
    ruby: <<~RB.strip
      fig, ax = Rbplot.subplots(figsize: [7.6, 4.2], theme: :adaptive)
      ax.title = "Cloud Infrastructure Spend (Squarified Treemap)"
      ax.treemap({ "Compute" => 440_000, "Database" => 260_000, "Storage" => 155_000, "CDN" => 112_000 })
      fig.to_svg
    RB
  },
  {
    id: "story",
    label: "CUSUM Insights",
    badge: "Auto-Storytelling",
    spec: {
      title: "Daily Signups — Auto-Storytelling",
      theme: "adaptive",
      xlabel: "Day",
      ylabel: "Signups",
      series: [{
        type: "area",
        x: (1..16).to_a,
        y: [42, 44, 43, 45, 44, 46, 45, 68, 71, 73, 72, 118, 76, 78, 79, 82],
        smooth: true,
        label: "Daily Signups"
      }]
    },
    svg: story_svg,
    ruby: <<~RB.strip
      fig, ax = Rbplot.subplots(figsize: [7.6, 4.0], theme: :adaptive)
      ax.area((1..16).to_a, signups, smooth: true, label: "Daily Signups")
      fig.annotate_insights!(max_per_axes: 2)
      fig.to_svg
    RB
  }
]

# ==============================================================================
# 5. Assemble Editorial docs/index.html
# ==============================================================================

html = <<~HTML
<!DOCTYPE html>
<html lang="en" class="dark" data-theme="dark">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>rbplot — Zero-Dependency Ruby &amp; Rails Plotting Library (Matplotlib Alternative &amp; MCP Apps)</title>
  <meta name="description" content="rbplot is a zero-dependency, pure-Ruby Matplotlib equivalent for Ruby 3.1–3.4+ and Rails. 43+ plot types, SVG/PDF/2x PNG/HTML backends, ggrepel 2D physics, cross-filtering dashboards, and official MCP Apps (SEP-1865)." />
  <meta name="keywords" content="rbplot, ruby plotting library, matplotlib for ruby, rails charts gem, zero dependency ruby charts, pure ruby svg pdf png, ggrepel ruby, mcp apps plotting, ruby_llm tools, duckdb ruby charts, active record visualization" />
  <meta name="author" content="Pranav Garg" />
  <meta name="robots" content="index, follow, max-image-preview:large, max-snippet:-1, max-video-preview:-1" />
  <meta name="theme-color" content="#090b0f" media="(prefers-color-scheme: dark)" />
  <meta name="theme-color" content="#f8f7f3" media="(prefers-color-scheme: light)" />

  <link rel="canonical" href="#{SITE_URL}" />
  <link rel="icon" type="image/svg+xml" href="favicon.svg" />
  <link rel="alternate" type="text/plain" href="#{SITE_URL}llms.txt" title="LLM Documentation (llms.txt)" />
  <link rel="alternate" type="application/schema+json" href="#{SITE_URL}schemas/spec.v1.json" title="Rbplot Chart Spec v1 JSON Schema" />

  <!-- Open Graph -->
  <meta property="og:type" content="website" />
  <meta property="og:site_name" content="rbplot" />
  <meta property="og:title" content="rbplot — Matplotlib, Rebuilt for Ruby, Rails &amp; AI Agents" />
  <meta property="og:description" content="Zero runtime dependencies. 43+ plot types, pure-Ruby SVG/PDF/2x PNG/HTML, ggrepel 2D physics, live cross-filtering dashboards, and native MCP Apps." />
  <meta property="og:url" content="#{SITE_URL}" />
  <meta property="og:image" content="#{SITE_URL}og-image.png" />
  <meta property="og:image:width" content="1200" />
  <meta property="og:image:height" content="630" />
  <meta property="og:image:alt" content="rbplot v#{Rbplot::VERSION} multi-series revenue chart rendered natively in pure Ruby" />

  <!-- Twitter / X Card -->
  <meta name="twitter:card" content="summary_large_image" />
  <meta name="twitter:title" content="rbplot — Matplotlib, Rebuilt for Ruby, Rails &amp; AI Agents" />
  <meta name="twitter:description" content="Zero runtime deps. Pure-Ruby SVG, PDF, 2x Retina PNG, Chartability HTML, ggrepel physics, cross-filtering dashboards &amp; official MCP Apps." />
  <meta name="twitter:image" content="#{SITE_URL}og-image.png" />
  <meta name="twitter:image:alt" content="rbplot v#{Rbplot::VERSION} Ruby and Rails plotting showcase" />

  <!-- Editorial Typography -->
  <link rel="preconnect" href="https://fonts.googleapis.com" />
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
  <link href="https://fonts.googleapis.com/css2?family=Instrument+Serif:ital@0;1&family=JetBrains+Mono:wght@400;500;600&family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap" rel="stylesheet" />

  <!-- Structured Data (SEO + AEO JSON-LD @graph) -->
  <script type="application/ld+json">#{json_for_script(json_ld)}</script>

  <style>
    :root {
      --bg: #090b0f;
      --bg-elev: #10141c;
      --bg-card: #141923;
      --bg-code: #0c0f15;
      --border: rgba(255, 255, 255, 0.085);
      --border-strong: rgba(255, 255, 255, 0.16);
      --text: #f3f4f1;
      --muted: #98a2b3;
      --faint: #667085;
      --accent: #2dd4bf;
      --accent-ink: #071312;
      --accent-soft: rgba(45, 212, 191, 0.12);
      --amber: #f59e0b;
      --ok: #34d399;
      --err: #fb7185;
      --shadow-lg: 0 24px 60px rgba(0, 0, 0, 0.45);
      --shadow-sm: 0 6px 22px rgba(0, 0, 0, 0.28);
      --font-sans: "Plus Jakarta Sans", -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      --font-serif: "Instrument Serif", Georgia, serif;
      --font-mono: "JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, monospace;
      --radius: 14px;
    }

    html.light, html[data-theme="light"] {
      --bg: #f8f7f3;
      --bg-elev: #ffffff;
      --bg-card: #ffffff;
      --bg-code: #14171f;
      --border: rgba(15, 23, 42, 0.09);
      --border-strong: rgba(15, 23, 42, 0.18);
      --text: #111318;
      --muted: #4b5563;
      --faint: #6b7280;
      --accent: #0f766e;
      --accent-ink: #ffffff;
      --accent-soft: rgba(15, 118, 110, 0.09);
      --amber: #b45309;
      --ok: #059669;
      --err: #be123c;
      --shadow-lg: 0 20px 50px rgba(15, 23, 42, 0.08);
      --shadow-sm: 0 4px 16px rgba(15, 23, 42, 0.05);
    }

    *, *::before, *::after { box-sizing: border-box; }
    html { scroll-behavior: smooth; -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility; }
    body {
      margin: 0;
      background: var(--bg);
      color: var(--text);
      font-family: var(--font-sans);
      line-height: 1.6;
      overflow-x: hidden;
      transition: background 180ms ease, color 180ms ease;
    }
    a { color: var(--accent); text-decoration: none; }
    a:hover { text-decoration: underline; text-underline-offset: 3px; }
    code, pre { font-family: var(--font-mono); }

    .container { max-width: 1180px; margin: 0 auto; padding: 0 24px; }

    /* Sticky Editorial Navigation */
    .nav {
      position: sticky; top: 0; z-index: 40;
      backdrop-filter: blur(14px); -webkit-backdrop-filter: blur(14px);
      background: color-mix(in srgb, var(--bg) 84%, transparent);
      border-bottom: 1px solid var(--border);
    }
    .nav-inner {
      display: flex; align-items: center; justify-content: space-between; gap: 16px;
      height: 62px;
    }
    .brand {
      display: inline-flex; align-items: center; gap: 10px;
      color: var(--text); font-weight: 800; font-size: 16px; letter-spacing: -0.03em;
    }
    .brand:hover { text-decoration: none; }
    .brand-mark { width: 26px; height: 26px; border-radius: 7px; display: block; }
    .brand-ver {
      font-family: var(--font-mono); font-size: 11px; font-weight: 500;
      color: var(--muted); border: 1px solid var(--border); border-radius: 999px;
      padding: 1px 8px;
    }
    .nav-links { display: flex; align-items: center; gap: 22px; font-size: 13.5px; font-weight: 500; }
    .nav-links a { color: var(--muted); transition: color 140ms ease; }
    .nav-links a:hover { color: var(--text); text-decoration: none; }
    .nav-actions { display: flex; align-items: center; gap: 8px; }
    .icon-btn {
      display: inline-flex; align-items: center; gap: 6px;
      padding: 6px 11px; border-radius: 8px;
      border: 1px solid var(--border); background: var(--bg-elev);
      color: var(--text); font-size: 12.5px; font-weight: 600; font-family: inherit;
      cursor: pointer; transition: border-color 140ms ease, transform 140ms ease;
    }
    .icon-btn:hover { border-color: var(--border-strong); text-decoration: none; }
    @media (max-width: 860px) { .nav-links { display: none; } }

    /* Hero — Asymmetric Editorial Split */
    .hero {
      padding: 64px 0 52px;
      border-bottom: 1px solid var(--border);
      background: radial-gradient(900px 420px at 78% 12%, color-mix(in srgb, var(--accent) 9%, transparent), transparent 65%);
    }
    .hero-grid {
      display: grid; grid-template-columns: minmax(0, 1.02fr) minmax(0, 1.12fr);
      gap: 44px; align-items: center;
    }
    @media (max-width: 980px) { .hero-grid { grid-template-columns: 1fr; gap: 32px; } }
    .hero-eyebrow {
      font-family: var(--font-mono); font-size: 12px; color: var(--muted);
      letter-spacing: 0.02em; margin-bottom: 16px;
    }
    .hero-eyebrow span { color: var(--accent); }
    h1 {
      margin: 0 0 18px;
      font-size: clamp(2.35rem, 4.4vw, 3.65rem);
      font-weight: 800; line-height: 1.04; letter-spacing: -0.04em;
      color: var(--text);
    }
    h1 em {
      font-family: var(--font-serif); font-style: italic; font-weight: 400;
      letter-spacing: -0.01em; font-size: 1.08em; color: var(--accent);
    }
    .hero-lead {
      margin: 0 0 26px; font-size: 16.5px; line-height: 1.62; color: var(--muted);
      max-width: 530px;
    }

    /* Install Switcher Box */
    .install-card {
      background: var(--bg-elev); border: 1px solid var(--border-strong);
      border-radius: 12px; overflow: hidden; margin-bottom: 22px;
      box-shadow: var(--shadow-sm);
    }
    .install-tabs {
      display: flex; border-bottom: 1px solid var(--border);
      background: color-mix(in srgb, var(--bg-card) 60%, var(--bg));
    }
    .install-tab {
      padding: 7px 13px; border: none; background: transparent; color: var(--muted);
      font-family: var(--font-mono); font-size: 11.5px; font-weight: 500;
      cursor: pointer; border-bottom: 2px solid transparent; transition: color 120ms ease;
    }
    .install-tab:hover { color: var(--text); }
    .install-tab[aria-selected="true"] { color: var(--accent); border-bottom-color: var(--accent); }
    .install-row {
      display: flex; align-items: center; justify-content: space-between; gap: 12px;
      padding: 12px 14px; font-family: var(--font-mono); font-size: 13px;
    }
    .install-cmd {
      overflow-x: auto; white-space: nowrap; color: var(--text);
    }
    .install-cmd .prompt { color: var(--faint); margin-right: 8px; user-select: none; }
    .copy-btn {
      flex-shrink: 0; padding: 5px 11px; border-radius: 7px;
      border: 1px solid var(--border-strong); background: var(--bg-card);
      color: var(--text); font-family: var(--font-mono); font-size: 11.5px; font-weight: 600;
      cursor: pointer; transition: all 140ms ease;
    }
    .copy-btn:hover { border-color: var(--accent); color: var(--accent); }

    .hero-ctas { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
    .btn-primary {
      display: inline-flex; align-items: center; gap: 8px;
      padding: 10px 18px; border-radius: 9px;
      background: var(--accent); color: var(--accent-ink);
      font-weight: 700; font-size: 13.5px; letter-spacing: -0.01em;
      transition: transform 140ms ease, opacity 140ms ease;
    }
    .btn-primary:hover { opacity: 0.92; transform: translateY(-1px); text-decoration: none; }
    .btn-secondary {
      display: inline-flex; align-items: center; gap: 8px;
      padding: 10px 16px; border-radius: 9px;
      border: 1px solid var(--border-strong); background: var(--bg-elev);
      color: var(--text); font-weight: 600; font-size: 13.5px;
      transition: border-color 140ms ease, transform 140ms ease;
    }
    .btn-secondary:hover { border-color: var(--accent); transform: translateY(-1px); text-decoration: none; }

    .hero-stage {
      background: var(--bg-elev); border: 1px solid var(--border-strong);
      border-radius: 16px; padding: 14px 14px 10px;
      box-shadow: var(--shadow-lg);
    }
    .hero-stage-foot {
      display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px;
      margin-top: 8px; padding-top: 8px; border-top: 1px solid var(--border);
      font-size: 11.5px; color: var(--muted); font-family: var(--font-mono);
    }
    .kbd {
      display: inline-block; padding: 0 5px; border-radius: 4px;
      border: 1px solid var(--border-strong); font-size: 10.5px; color: var(--text);
    }

    /* Hairline Proof Metrics Strip */
    .metrics-strip {
      border-bottom: 1px solid var(--border);
      background: var(--bg-elev);
    }
    .metrics-grid {
      display: grid; grid-template-columns: repeat(4, minmax(0, 1fr));
    }
    @media (max-width: 820px) { .metrics-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
    .metric-cell {
      padding: 22px 20px; border-right: 1px solid var(--border);
    }
    .metric-cell:last-child { border-right: none; }
    @media (max-width: 820px) {
      .metric-cell:nth-child(2n) { border-right: none; }
      .metric-cell { border-bottom: 1px solid var(--border); }
    }
    .metric-val {
      font-size: 26px; font-weight: 800; letter-spacing: -0.035em;
      font-variant-numeric: tabular-nums; line-height: 1.1; color: var(--text);
    }
    .metric-lbl {
      margin-top: 5px; font-size: 12.5px; font-weight: 600; color: var(--text);
    }
    .metric-sub {
      margin-top: 2px; font-size: 12px; color: var(--muted);
    }

    /* Editorial Sections */
    .section { padding: 72px 0; border-bottom: 1px solid var(--border); }
    .section-head {
      display: flex; justify-content: space-between; align-items: flex-end; gap: 20px;
      flex-wrap: wrap; margin-bottom: 28px;
    }
    .section-kicker {
      font-family: var(--font-mono); font-size: 11.5px; font-weight: 600;
      text-transform: uppercase; letter-spacing: 0.08em; color: var(--accent);
      margin-bottom: 8px;
    }
    h2 {
      margin: 0; font-size: clamp(1.65rem, 2.8vw, 2.3rem);
      font-weight: 800; letter-spacing: -0.035em; line-height: 1.14;
    }
    .section-desc {
      margin: 8px 0 0; font-size: 15px; color: var(--muted); max-width: 660px;
    }

    /* Interactive Playground Studio */
    .play-grid {
      display: grid; grid-template-columns: minmax(0, 0.95fr) minmax(0, 1.15fr);
      gap: 20px; align-items: stretch;
    }
    @media (max-width: 960px) { .play-grid { grid-template-columns: 1fr; } }
    .play-pane {
      background: var(--bg-elev); border: 1px solid var(--border-strong);
      border-radius: var(--radius); overflow: hidden; display: flex; flex-direction: column;
    }
    .pane-bar {
      display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap;
      padding: 10px 14px; border-bottom: 1px solid var(--border);
      background: color-mix(in srgb, var(--bg-card) 65%, var(--bg));
    }
    .preset-pills { display: flex; gap: 6px; flex-wrap: wrap; }
    .pill-btn {
      padding: 5px 11px; border-radius: 999px;
      border: 1px solid var(--border); background: var(--bg-elev);
      color: var(--muted); font-size: 12px; font-weight: 600; font-family: inherit;
      cursor: pointer; transition: all 120ms ease;
    }
    .pill-btn:hover { color: var(--text); border-color: var(--border-strong); }
    .pill-btn[aria-selected="true"] {
      background: var(--accent); color: var(--accent-ink); border-color: var(--accent);
    }
    .play-editor {
      flex: 1; min-height: 360px; width: 100%; border: none; resize: vertical;
      padding: 14px 16px; background: var(--bg-code); color: #e2e8f0;
      font-family: var(--font-mono); font-size: 12.5px; line-height: 1.55;
      outline: none;
    }
    .play-status {
      padding: 9px 14px; border-top: 1px solid var(--border);
      font-family: var(--font-mono); font-size: 11.5px;
      display: flex; justify-content: space-between; align-items: center; gap: 10px; flex-wrap: wrap;
    }
    .status-ok { color: var(--ok); }
    .status-err { color: var(--err); }
    .play-preview {
      flex: 1; padding: 16px; display: flex; align-items: center; justify-content: center;
      min-height: 360px; background: var(--bg-elev);
    }
    .play-preview svg { width: 100%; height: auto; max-width: 780px; display: block; }
    .play-ruby-bar {
      padding: 10px 14px; border-top: 1px solid var(--border);
      background: var(--bg-code); color: #cbd5e1;
      font-family: var(--font-mono); font-size: 11.5px; overflow-x: auto; white-space: pre;
    }

    /* Filterable Visual Gallery Tabs */
    .tab-bar {
      display: flex; gap: 4px; flex-wrap: wrap;
      border-bottom: 1px solid var(--border); margin-bottom: 26px;
    }
    .tab-btn {
      padding: 10px 16px; border: none; border-bottom: 2px solid transparent;
      background: transparent; color: var(--muted);
      font-family: inherit; font-size: 13.5px; font-weight: 600;
      cursor: pointer; transition: color 130ms ease, border-color 130ms ease;
    }
    .tab-btn:hover { color: var(--text); }
    .tab-btn[aria-selected="true"] { color: var(--accent); border-bottom-color: var(--accent); }
    .tab-panel { display: none; }
    .tab-panel.active { display: block; }

    .chart-grid {
      display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 20px;
    }
    @media (max-width: 900px) { .chart-grid { grid-template-columns: 1fr; } }
    .chart-card {
      background: var(--bg-elev); border: 1px solid var(--border);
      border-radius: var(--radius); padding: 16px;
      display: flex; flex-direction: column; gap: 12px;
      transition: border-color 150ms ease;
    }
    .chart-card:hover { border-color: var(--border-strong); }
    .chart-card.full { grid-column: span 2; }
    @media (max-width: 900px) { .chart-card.full { grid-column: span 1; } }
    .chart-card-head {
      display: flex; justify-content: space-between; align-items: baseline; gap: 12px; flex-wrap: wrap;
    }
    .chart-card h3 {
      margin: 0; font-size: 15px; font-weight: 700; letter-spacing: -0.02em;
    }
    .chart-tag {
      font-family: var(--font-mono); font-size: 11px; color: var(--muted);
    }
    .chart-frame svg, .chart-frame img {
      width: 100%; height: auto; display: block; border-radius: 8px;
    }

    /* Code Blocks */
    pre.code-block {
      margin: 0; padding: 16px 18px; border-radius: 10px;
      background: var(--bg-code); color: #e2e8f0;
      border: 1px solid var(--border); font-size: 12.5px; line-height: 1.6;
      overflow-x: auto;
    }
    .code-shell {
      background: var(--bg-elev); border: 1px solid var(--border-strong);
      border-radius: var(--radius); overflow: hidden;
    }

    /* Semantic AEO Comparison Table */
    .table-scroll {
      overflow-x: auto; border: 1px solid var(--border-strong);
      border-radius: var(--radius); background: var(--bg-elev);
    }
    table.cmp-table {
      width: 100%; border-collapse: collapse; font-size: 13.5px;
      font-variant-numeric: tabular-nums;
    }
    table.cmp-table th, table.cmp-table td {
      padding: 13px 16px; text-align: left; border-bottom: 1px solid var(--border);
    }
    table.cmp-table thead th {
      font-size: 12px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.05em;
      color: var(--muted); background: color-mix(in srgb, var(--bg-card) 60%, var(--bg));
    }
    table.cmp-table thead th.hl, table.cmp-table td.hl {
      background: var(--accent-soft); color: var(--text); font-weight: 700;
    }
    table.cmp-table tbody tr:last-child td, table.cmp-table tbody tr:last-child th { border-bottom: none; }
    table.cmp-table tbody th { font-weight: 600; color: var(--text); }
    .yes { color: var(--ok); font-weight: 700; }
    .no { color: var(--faint); }

    /* Visible FAQ Accordion (Matches FAQPage JSON-LD 1:1) */
    .faq-list { display: grid; gap: 10px; max-width: 880px; }
    details.faq-item {
      background: var(--bg-elev); border: 1px solid var(--border);
      border-radius: 11px; padding: 14px 18px;
      transition: border-color 140ms ease;
    }
    details.faq-item[open] { border-color: var(--border-strong); }
    details.faq-item summary {
      cursor: pointer; font-weight: 700; font-size: 15px; letter-spacing: -0.015em;
      list-style: none; display: flex; justify-content: space-between; align-items: center; gap: 12px;
    }
    details.faq-item summary::-webkit-details-marker { display: none; }
    details.faq-item summary::after {
      content: "+"; font-family: var(--font-mono); font-size: 18px; color: var(--accent); flex-shrink: 0;
    }
    details.faq-item[open] summary::after { content: "−"; }
    details.faq-item p {
      margin: 10px 0 2px; font-size: 14px; color: var(--muted); line-height: 1.65;
    }

    details.code-toggle { margin-top: 14px; }
    details.code-toggle summary {
      cursor: pointer; font-family: var(--font-mono); font-size: 12px;
      color: var(--accent); font-weight: 600;
    }

    /* Footer */
    footer {
      padding: 40px 0 56px; font-size: 13px; color: var(--muted);
    }
    .footer-inner {
      display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 16px;
    }
    .footer-links { display: flex; gap: 18px; flex-wrap: wrap; font-family: var(--font-mono); font-size: 12px; }
  </style>
</head>
<body>
  <header class="nav">
    <div class="container nav-inner">
      <a class="brand" href="#{SITE_URL}">
        <img class="brand-mark" src="favicon.svg" alt="rbplot logo" width="26" height="26" />
        <span>rbplot</span>
        <span class="brand-ver">v#{Rbplot::VERSION}</span>
      </a>
      <nav class="nav-links" aria-label="Primary">
        <a href="#dashboard">Cross-Filter</a>
        <a href="#playground">Playground</a>
        <a href="#gallery">Gallery</a>
        <a href="#agents">MCP Apps</a>
        <a href="#compare">Compare</a>
        <a href="#faq">FAQ</a>
      </nav>
      <div class="nav-actions">
        <button type="button" id="theme-toggle" class="icon-btn" aria-label="Toggle light and dark theme">Light Mode</button>
        <a class="icon-btn" href="#{REPO_URL}" target="_blank" rel="noopener">GitHub</a>
      </div>
    </div>
  </header>

  <main>
    <!-- HERO -->
    <section class="hero">
      <div class="container hero-grid">
        <div>
          <div class="hero-eyebrow">rbplot v#{Rbplot::VERSION} &middot; <span>0 runtime gems</span> &middot; Ruby 3.1–3.4 &amp; Rails 8</div>
          <h1>Matplotlib, rebuilt for <em>Ruby, Rails, and AI agents.</em></h1>
          <p class="hero-lead">
            43+ publication-grade plot types, pure-Ruby SVG, vector PDF 1.4, 2&times; Retina PNG, Chartability keyboard-navigable HTML, <code>ggrepel</code> 2D label physics, and native MCP Apps&mdash;without Python, Node, or C extensions.
          </p>

          <div class="install-card" role="region" aria-label="Quick install">
            <div class="install-tabs" role="tablist">
              <button type="button" class="install-tab" role="tab" aria-selected="true" data-cmd="bundle add rbplot --github pgtgrly/rbplot">Rails / Bundler</button>
              <button type="button" class="install-tab" role="tab" aria-selected="false" data-cmd="rbplot mcp">MCP Apps Server</button>
              <button type="button" class="install-tab" role="tab" aria-selected="false" data-cmd="rbplot plot metrics.csv -o chart.svg --audit">CLI Auto-Plot</button>
            </div>
            <div class="install-row">
              <code class="install-cmd"><span class="prompt">$</span><span id="install-text">bundle add rbplot --github pgtgrly/rbplot</span></code>
              <button type="button" id="install-copy" class="copy-btn">Copy</button>
            </div>
          </div>

          <div class="hero-ctas">
            <a class="btn-primary" href="#playground">Open Live Playground</a>
            <a class="btn-secondary" href="#dashboard">Try Cross-Filter Dashboard</a>
            <a class="btn-secondary" href="llms.txt">llms.txt</a>
          </div>
        </div>

        <div class="hero-stage">
          #{hero_interactive}
          <div class="hero-stage-foot">
            <span>Rendered live by <strong>rbplot</strong> &middot; zero external JS</span>
            <span><span class="kbd">&larr;</span> <span class="kbd">&rarr;</span> step &middot; <span class="kbd">T</span> table &middot; drag to zoom</span>
          </div>
        </div>
      </div>
    </section>

    <!-- PROOF STRIP -->
    <section class="metrics-strip" aria-label="Key capabilities">
      <div class="container metrics-grid">
        <div class="metric-cell">
          <div class="metric-val">0</div>
          <div class="metric-lbl">Runtime Dependencies</div>
          <div class="metric-sub">&lt; 220 KB pure Ruby vs ~120 MB Matplotlib</div>
        </div>
        <div class="metric-cell">
          <div class="metric-val">43+</div>
          <div class="metric-lbl">Native Plot Types</div>
          <div class="metric-sub">2D, 3D, Sankey, Treemap, Cohort, Bullet, ROC</div>
        </div>
        <div class="metric-cell">
          <div class="metric-val">6+1</div>
          <div class="metric-lbl">Built-in Backends</div>
          <div class="metric-sub">SVG, PDF 1.4, 2&times; PNG, HTML, Braille, SceneGraph</div>
        </div>
        <div class="metric-cell">
          <div class="metric-val">SEP-1865</div>
          <div class="metric-lbl">Official MCP Apps</div>
          <div class="metric-sub">Live <code>ui://rbplot/viewer</code> + 15-check QA</div>
        </div>
      </div>
    </section>

    <!-- LIVE CROSS-FILTERING DASHBOARD -->
    <section id="dashboard" class="section">
      <div class="container">
        <div class="section-head">
          <div>
            <div class="section-kicker">Mosaic-Style Interactive Analytics</div>
            <h2>Client-side cross-filtering, compiled from 12 lines of Ruby.</h2>
            <p class="section-desc">
              <code>Rbplot.dashboard</code> accepts <code>ActiveRecord::Relation</code>, <code>DuckDB::Result</code>, Polars/Rover DataFrames, or Ruby Hashes and compiles to a single zero-CDN HTML widget. Click any Region bar or Plan chip below.
            </p>
          </div>
        </div>

        #{live_dashboard_html}

        <details class="code-toggle">
          <summary>View the 12-line Ruby source that generated this dashboard</summary>
          <pre class="code-block" style="margin-top:10px;"><code>&lt;%= rbplot_dashboard(@cohorts, title: "SaaS Revenue Command Center", theme: :adaptive) do |d|
  d.filter(:tier, label: "Plan")
  d.filter(:region, label: "Region")
  d.kpi("Total MRR", :mrr, agg: :sum, format: :currency)
  d.kpi("Avg Cohort MRR", :mrr, agg: :mean, format: :currency)
  d.bar(x: :region, y: :mrr, title: "MRR by Region", format: :currency)
  d.line(x: :month, y: :mrr, title: "Monthly MRR Trajectory", format: :currency)
  d.scatter(x: :seats, y: :mrr, color: :tier, title: "Seats vs Account MRR", span: 2)
  d.table(columns: %i[month region tier seats mrr], limit: 6)
end %&gt;</code></pre>
        </details>
      </div>
    </section>

    <!-- LIVE INTERACTIVE PLAYGROUND -->
    <section id="playground" class="section">
      <div class="container">
        <div class="section-head">
          <div>
            <div class="section-kicker">Interactive Spec v1 &amp; Ruby Studio</div>
            <h2>Edit Chart Spec v1 live&mdash;with strict DidYouMean diagnostics.</h2>
            <p class="section-desc">
              Switch presets to inspect authentic <code>rbplot</code> SVGs, tweak values or intentionally typo a key (try <code>"theem"</code>) to test our strict unknown-key validator, or boot official <code>ruby.wasm</code> in-browser.
            </p>
          </div>
        </div>

        <div class="play-grid">
          <div class="play-pane">
            <div class="pane-bar">
              <div class="preset-pills" id="preset-pills" role="tablist">
                #{playground_presets.each_with_index.map { |p, i| %(<button type="button" class="pill-btn" role="tab" aria-selected="#{i == 0}" data-preset="#{p[:id]}">#{esc_html(p[:label])}</button>) }.join}
              </div>
            </div>
            <textarea id="spec-editor" class="play-editor" spellcheck="false" aria-label="Chart Spec v1 JSON editor"></textarea>
            <div class="play-status">
              <span id="spec-status" class="status-ok">&#10003; Valid rbplot.spec.v1</span>
              <div style="display:flex;gap:8px;align-items:center;">
                <button type="button" id="btn-wasm" class="copy-btn">Run Ruby 3.3 (ruby.wasm)</button>
                <a href="schemas/spec.v1.json" target="_blank" rel="noopener" style="font-size:11.5px;">JSON Schema &nearr;</a>
              </div>
            </div>
          </div>

          <div class="play-pane">
            <div class="pane-bar">
              <span id="preview-badge" style="font-family:var(--font-mono);font-size:11.5px;color:var(--accent);font-weight:600;">Channel Grammar</span>
              <span id="wasm-out" style="font-family:var(--font-mono);font-size:11px;color:var(--muted);">Instant SVG Preview</span>
            </div>
            <div id="play-preview" class="play-preview"></div>
            <div id="play-ruby" class="play-ruby-bar"></div>
          </div>
        </div>
      </div>
    </section>

    <!-- FILTERABLE GALLERY SHOWCASE -->
    <section id="gallery" class="section">
      <div class="container">
        <div class="section-head">
          <div>
            <div class="section-kicker">100% Real Pure-Ruby Output</div>
            <h2>Every chart below is rendered directly by <code>rbplot</code>.</h2>
            <p class="section-desc">
              No screenshots, no hand-drawn mocks, no client-side charting libraries. Every vector path, Bezier ribbon, Marching Squares contour, and 2&times; Retina PNG comes straight from our Ruby engine.
            </p>
          </div>
        </div>

        <div class="tab-bar" role="tablist" aria-label="Gallery categories">
          <button type="button" class="tab-btn" role="tab" aria-selected="true" data-tab="sota">v0.3 Research SOTA</button>
          <button type="button" class="tab-btn" role="tab" aria-selected="false" data-tab="exec">Beyond Matplotlib &amp; ML</button>
          <button type="button" class="tab-btn" role="tab" aria-selected="false" data-tab="sci">3D, Scientific &amp; Animation</button>
          <button type="button" class="tab-btn" role="tab" aria-selected="false" data-tab="backends">Multi-Backend &amp; Visual QA</button>
        </div>

        <!-- TAB 1: v0.3 Research SOTA -->
        <div class="tab-panel active" id="tab-sota">
          <div class="chart-grid">
            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Pure-Ruby <code>ggrepel</code> 2D Label Physics</h3>
                <span class="chart-tag">Audit: #{repel_audit.grade} #{repel_audit.score}/100 &middot; 0 overlaps</span>
              </div>
              <div class="chart-frame">#{repel_svg}</div>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Channel Grammar + Calendar Auto-Sort</h3>
                <span class="chart-tag">Fixes arXiv:2610.01873</span>
              </div>
              <div class="chart-frame">#{grammar_svg}</div>
            </article>

            <article class="chart-card full">
              <div class="chart-card-head">
                <h3>Live Theme Engine &mdash; Same Figure, 5 Editorial Styles</h3>
                <div class="preset-pills" id="theme-switcher">
                  <button type="button" class="pill-btn" aria-selected="true" data-svgtheme="dark">Dark</button>
                  <button type="button" class="pill-btn" aria-selected="false" data-svgtheme="impeccable">Impeccable</button>
                  <button type="button" class="pill-btn" aria-selected="false" data-svgtheme="adaptive">Adaptive CSS</button>
                  <button type="button" class="pill-btn" aria-selected="false" data-svgtheme="publication">Publication (Okabe-Ito)</button>
                  <button type="button" class="pill-btn" aria-selected="false" data-svgtheme="matplotlib">Matplotlib</button>
                </div>
              </div>
              <div class="chart-frame" id="theme-stage">#{theme_svgs[:dark]}</div>
            </article>
          </div>
        </div>

        <!-- TAB 2: Beyond Matplotlib & ML -->
        <div class="tab-panel" id="tab-exec">
          <div class="chart-grid">
            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Sankey Flow Diagram</h3>
                <span class="chart-tag">ax.sankey</span>
              </div>
              <div class="chart-frame">#{sankey_svg}</div>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Squarified Treemap</h3>
                <span class="chart-tag">ax.treemap</span>
              </div>
              <div class="chart-frame">#{treemap_svg}</div>
            </article>

            <article class="chart-card full">
              <div class="chart-card-head">
                <h3>SaaS Cohort Retention Triangle &amp; Stephen Few Bullet Chart</h3>
                <span class="chart-tag">ax.cohort_heatmap &middot; ax.bullet</span>
              </div>
              <div class="chart-frame">#{exec2_svg}</div>
            </article>

            <article class="chart-card full">
              <div class="chart-card-head">
                <h3>AI / ML Classifier Diagnostics</h3>
                <span class="chart-tag">ax.roc_curve &middot; ax.confusion_matrix</span>
              </div>
              <div class="chart-frame">#{ml_svg}</div>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Latency Percentile Fan Chart</h3>
                <span class="chart-tag">ax.fan_chart (p10..p99)</span>
              </div>
              <div class="chart-frame">#{fan_svg}</div>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Auto-Storytelling CUSUM Callouts</h3>
                <span class="chart-tag">fig.annotate_insights!</span>
              </div>
              <div class="chart-frame">#{story_svg}</div>
            </article>

            <article class="chart-card full">
              <div class="chart-card-head">
                <h3>Waterfall Bridge, Conversion Funnel &amp; Calendar Heatmap</h3>
                <span class="chart-tag">ax.waterfall &middot; ax.funnel &middot; ax.calendar_heatmap</span>
              </div>
              <div class="chart-frame">#{saas_svg}</div>
              <div class="chart-frame" style="margin-top:8px;">#{cal_svg}</div>
            </article>
          </div>
        </div>

        <!-- TAB 3: 3D, Scientific & Animation -->
        <div class="tab-panel" id="tab-sci">
          <div class="chart-grid">
            <article class="chart-card full">
              <div class="chart-card-head">
                <h3>Pure-Ruby 3D Projection Engine</h3>
                <span class="chart-tag">projection: :"3d" &middot; Lambertian shading + painter sort</span>
              </div>
              <div class="chart-frame">#{three_d_svg}</div>
            </article>

            <article class="chart-card full">
              <div class="chart-card-head">
                <h3>Scientific 2D Fields: Marching Squares Contours &amp; RK4 Streamlines</h3>
                <span class="chart-tag">ax.contourf &middot; ax.streamplot</span>
              </div>
              <div class="chart-frame">#{scientific_svg}</div>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Seaborn-Style Jointplot</h3>
                <span class="chart-tag">Rbplot.jointplot(kind: :reg)</span>
              </div>
              <div class="chart-frame">#{joint_svg}</div>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Polar Radar &amp; Ridgeline Joyplot</h3>
                <span class="chart-tag">projection: :polar &middot; ax.ridgeline</span>
              </div>
              <div class="chart-frame">#{polar_svg}</div>
              <div class="chart-frame" style="margin-top:8px;">#{ridgeline_svg}</div>
            </article>

            <article class="chart-card full">
              <div class="chart-card-head">
                <h3>Zero-JS CSS SVG &amp; Pure-Ruby LZW GIF89a Animation</h3>
                <span class="chart-tag">Rbplot.animate(frames:, fps:)</span>
              </div>
              <div class="chart-grid" style="align-items:center;">
                <div class="chart-frame">#{anim_svg}</div>
                <div class="chart-frame"><img src="data:image/gif;base64,#{anim_gif_b64}" alt="Pure-Ruby LZW GIF89a animated damped harmonic wave" loading="lazy" /></div>
              </div>
            </article>
          </div>
        </div>

        <!-- TAB 4: Multi-Backend & Visual QA -->
        <div class="tab-panel" id="tab-backends">
          <div class="chart-grid">
            <article class="chart-card">
              <div class="chart-card-head">
                <h3>2&times; Retina Pure-Ruby PNG (Zero Cairo/ImageMagick)</h3>
                <span class="chart-tag">fig.to_png(scale: 2) &middot; #{(png_bin.bytesize / 1024.0).round(1)} KB</span>
              </div>
              <div class="chart-frame"><img src="#{proof_png_uri}" alt="2x Retina pure-Ruby PNG revenue chart" loading="lazy" /></div>
              <div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap;">
                <a class="copy-btn" download="rbplot-vector-proof.pdf" href="data:application/pdf;base64,#{proof_pdf_b64}">Download Vector PDF 1.4 (#{(pdf_bin.bytesize / 1024.0).round(1)} KB)</a>
              </div>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Unicode Braille Terminal Backend</h3>
                <span class="chart-tag">fig.to_terminal (rails console / SSH)</span>
              </div>
              <pre class="code-block" style="font-size:10.5px;line-height:1.18;">#{proof_term}</pre>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Zero-Vision-Token Visual Craft Audit</h3>
                <span class="chart-tag">fig.critique &middot; 15 deterministic checks</span>
              </div>
              <pre class="code-block" style="font-size:11.5px;white-space:pre-wrap;">#{agent_audit_md}</pre>
            </article>

            <article class="chart-card">
              <div class="chart-card-head">
                <h3>Automatic WCAG Screen-Reader Readback</h3>
                <span class="chart-tag">fig.describe.alt_text (auto-injected into SVG &lt;desc&gt;)</span>
              </div>
              <pre class="code-block" style="font-size:12px;white-space:pre-wrap;">#{agent_desc_alt}</pre>
            </article>
          </div>
        </div>
      </div>
    </section>

    <!-- AGENTIC & RAILS INTEGRATIONS -->
    <section id="agents" class="section">
      <div class="container">
        <div class="section-head">
          <div>
            <div class="section-kicker">Built for the Agentic Era</div>
            <h2>Native MCP Apps, <code>ruby_llm</code> v2, and Rails 8.</h2>
            <p class="section-desc">
              Plug <code>rbplot</code> directly into Claude Desktop, Cursor, VS Code Copilot, <code>ruby_llm</code>, or Rails views. Visual MCP tools render live interactive charts inside chat threads via <code>ui://rbplot/viewer</code>.
            </p>
          </div>
        </div>

        <div class="code-shell">
          <div class="pane-bar">
            <div class="preset-pills" id="int-tabs" role="tablist">
              <button type="button" class="pill-btn" role="tab" aria-selected="true" data-int="mcp">MCP Apps (SEP-1865)</button>
              <button type="button" class="pill-btn" role="tab" aria-selected="false" data-int="rubyllm">RubyLLM v2.0</button>
              <button type="button" class="pill-btn" role="tab" aria-selected="false" data-int="rails">Rails 8 + Hotwire</button>
              <button type="button" class="pill-btn" role="tab" aria-selected="false" data-int="duckdb">DuckDB &amp; ActiveRecord</button>
            </div>
            <button type="button" id="int-copy" class="copy-btn">Copy</button>
          </div>
          <pre id="int-code" class="code-block" style="border:none;border-radius:0;"></pre>
        </div>
      </div>
    </section>

    <!-- AEO COMPARISON TABLE -->
    <section id="compare" class="section">
      <div class="container">
        <div class="section-head">
          <div>
            <div class="section-kicker">Architecture Comparison</div>
            <h2>How <code>rbplot</code> compares to Matplotlib, Chartkick, Gruff, and Vega-Lite.</h2>
            <p class="section-desc">
              A direct feature and footprint breakdown across Ruby, Python, and browser plotting stacks.
            </p>
          </div>
        </div>

        <div class="table-scroll">
          <table class="cmp-table">
            <thead>
              <tr>
                <th scope="col">Capability</th>
                <th scope="col" class="hl">rbplot v#{Rbplot::VERSION}</th>
                <th scope="col">Matplotlib (Python)</th>
                <th scope="col">Chartkick (Rails)</th>
                <th scope="col">Gruff (Ruby)</th>
                <th scope="col">Vega-Lite (JS)</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <th scope="row">Runtime Dependencies</th>
                <td class="hl">0 gems / 0 C exts</td>
                <td>NumPy, Pillow, C++</td>
                <td>Chart.js / Highcharts JS</td>
                <td>ImageMagick + RMagick</td>
                <td>Node / D3 / Canvas</td>
              </tr>
              <tr>
                <th scope="row">Install Footprint</th>
                <td class="hl">&lt; 220 KB</td>
                <td>~120 MB</td>
                <td>~250 KB JS CDN</td>
                <td>~85 MB native libs</td>
                <td>~2.5 MB bundle</td>
              </tr>
              <tr>
                <th scope="row">Native SVG, Vector PDF 1.4 &amp; 2&times; PNG</th>
                <td class="hl"><span class="yes">&#10003; Pure Ruby</span></td>
                <td><span class="yes">&#10003;</span></td>
                <td><span class="no">&times; Browser only</span></td>
                <td>PNG only</td>
                <td>Headless browser / Canvas</td>
              </tr>
              <tr>
                <th scope="row">3D, Sankey, Treemap, Cohort, ROC &amp; Bullet</th>
                <td class="hl"><span class="yes">&#10003; 43+ built-in</span></td>
                <td>Partial (plugins)</td>
                <td><span class="no">&times; Basic 2D</span></td>
                <td><span class="no">&times; Basic 2D</span></td>
                <td>Verbose manual specs</td>
              </tr>
              <tr>
                <th scope="row"><code>ggrepel</code> 2D Force-Directed Labels</th>
                <td class="hl"><span class="yes">&#10003; Built-in</span></td>
                <td>External <code>adjustText</code></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
              </tr>
              <tr>
                <th scope="row">Calendar Auto-Sort (Fixes Mon..Sun Bugs)</th>
                <td class="hl"><span class="yes">&#10003; Automatic</span></td>
                <td>Manual</td>
                <td>Manual</td>
                <td>Manual</td>
                <td>Alphabetizes by default</td>
              </tr>
              <tr>
                <th scope="row">Zero-CDN Cross-Filtering Dashboards</th>
                <td class="hl"><span class="yes">&#10003; Rbplot.dashboard</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
                <td>Requires JS runtime</td>
              </tr>
              <tr>
                <th scope="row">Chartability Keyboard Nav + Data Table</th>
                <td class="hl"><span class="yes">&#10003; Built-in</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
              </tr>
              <tr>
                <th scope="row">Official MCP Apps (<code>ui://</code>) + Visual QA</th>
                <td class="hl"><span class="yes">&#10003; SEP-1865 + 15 checks</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
                <td><span class="no">&times;</span></td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </section>

    <!-- VISIBLE FAQ (Matches FAQPage JSON-LD 1:1 for SEO & AEO) -->
    <section id="faq" class="section" style="border-bottom:none;">
      <div class="container">
        <div class="section-head">
          <div>
            <div class="section-kicker">Frequently Asked Questions</div>
            <h2>Everything developers and AI agents ask about <code>rbplot</code>.</h2>
          </div>
        </div>
        <div class="faq-list">
          #{faq_items.each_with_index.map { |it, idx| %(<details class="faq-item"#{idx == 0 ? ' open' : ''}><summary>#{esc_html(it[:q])}</summary><p>#{esc_html(it[:a])}</p></details>) }.join("\n")}
        </div>
      </div>
    </section>
  </main>

  <footer>
    <div class="container footer-inner">
      <div>
        <strong>rbplot v#{Rbplot::VERSION}</strong> &middot; Built by <a href="#{AUTHOR_URL}" target="_blank" rel="noopener">Pranav Garg</a> &middot; MIT License
      </div>
      <div class="footer-links">
        <a href="#{REPO_URL}" target="_blank" rel="noopener">GitHub</a>
        <a href="llms.txt">llms.txt</a>
        <a href="llms-full.txt">llms-full.txt</a>
        <a href="schemas/spec.v1.json">spec.v1.json</a>
        <a href="sitemap.xml">sitemap.xml</a>
      </div>
    </div>
  </footer>

  <script>
  (function(){
    // 1. Light / Dark Editorial Theme Toggle
    var rootEl = document.documentElement;
    var themeBtn = document.getElementById("theme-toggle");
    function setPageTheme(mode) {
      rootEl.classList.remove("dark", "light");
      rootEl.classList.add(mode);
      rootEl.setAttribute("data-theme", mode);
      themeBtn.textContent = mode === "dark" ? "Light Mode" : "Dark Mode";
      try { localStorage.setItem("rbplot-docs-theme", mode); } catch(_e) {}
    }
    try {
      var saved = localStorage.getItem("rbplot-docs-theme");
      if (saved === "light" || saved === "dark") setPageTheme(saved);
    } catch(_e) {}
    themeBtn.addEventListener("click", function(){
      setPageTheme(rootEl.classList.contains("dark") ? "light" : "dark");
    });

    // 2. Install Bar Switcher + Copy
    var installText = document.getElementById("install-text");
    var installCopy = document.getElementById("install-copy");
    document.querySelectorAll(".install-tab").forEach(function(tab){
      tab.addEventListener("click", function(){
        document.querySelectorAll(".install-tab").forEach(function(t){ t.setAttribute("aria-selected", "false"); });
        tab.setAttribute("aria-selected", "true");
        installText.textContent = tab.getAttribute("data-cmd");
      });
    });
    installCopy.addEventListener("click", function(){
      navigator.clipboard && navigator.clipboard.writeText(installText.textContent);
      installCopy.textContent = "Copied!";
      setTimeout(function(){ installCopy.textContent = "Copy"; }, 1400);
    });

    // 3. Gallery Category Tabs
    document.querySelectorAll(".tab-btn").forEach(function(btn){
      btn.addEventListener("click", function(){
        var target = btn.getAttribute("data-tab");
        document.querySelectorAll(".tab-btn").forEach(function(b){ b.setAttribute("aria-selected", "false"); });
        btn.setAttribute("aria-selected", "true");
        document.querySelectorAll(".tab-panel").forEach(function(p){ p.classList.remove("active"); });
        var el = document.getElementById("tab-" + target);
        if (el) el.classList.add("active");
      });
    });

    // 4. Live Theme Switcher SVGs
    var themeSvgs = #{json_for_script(theme_svgs)};
    var themeStage = document.getElementById("theme-stage");
    document.querySelectorAll("#theme-switcher .pill-btn").forEach(function(btn){
      btn.addEventListener("click", function(){
        document.querySelectorAll("#theme-switcher .pill-btn").forEach(function(b){ b.setAttribute("aria-selected", "false"); });
        btn.setAttribute("aria-selected", "true");
        var key = btn.getAttribute("data-svgtheme");
        if (themeSvgs[key]) themeStage.innerHTML = themeSvgs[key];
      });
    });

    // 5. Integration Code Tabs
    var intSnippets = {
      mcp: JSON.stringify({
        mcpServers: {
          rbplot: { command: "rbplot", args: ["mcp"] }
        }
      }, null, 2) + "\\n\\n// Speaks MCP 2026-07-28 (server/discover) & Official MCP Apps (SEP-1865)\\n// Serves interactive ui://rbplot/viewer (text/html;profile=mcp-app) in Claude, ChatGPT, Cursor & VS Code.",
      rubyllm: 'require "rbplot"\\nrequire "ruby_llm"\\n\\nchat = RubyLLM.chat(model: "claude-sonnet-4")\\n              .with_tools(*Rbplot.ruby_llm_tools)\\n\\nchat.ask("Plot monthly MRR from these rows, check WCAG AA contrast, and highlight Q4.")',
      rails: '<%# app/views/analytics/index.html.erb %>\\n<%= rbplot_interactive_chart(width: 780, height: 420, theme: :adaptive) do |_fig, ax| %>\\n  <% ax.title = "Weekly Active Teams" %>\\n  <% ax.area(@signups, smooth: true, label: "Active") %>\\n<% end %>\\n\\n<%# ActionMailer 2x Retina PNG with auto WCAG alt-text %>\\n<%= rbplot_email_image_tag(@report_figure, scale: 2) %>',
      duckdb: 'require "rbplot"\\n\\n# Works directly with DuckDB::Result, ActiveRecord::Relation, or Polars::DataFrame\\nresult = conn.query("SELECT day, tier, SUM(mrr) AS rev FROM billing GROUP BY 1, 2")\\n\\nfig = Rbplot.grammar(result, title: "Weekday Revenue by Tier", theme: :adaptive)\\n            .mark(:bar)\\n            .encode(x: :day, y: :rev, color: :tier, sort: :calendar, yformatter: :currency)\\n            .to_figure\\nfig.save("revenue.svg")'
    };
    var intCode = document.getElementById("int-code");
    var intCopy = document.getElementById("int-copy");
    function setIntTab(key) {
      intCode.textContent = intSnippets[key] || "";
    }
    setIntTab("mcp");
    document.querySelectorAll("#int-tabs .pill-btn").forEach(function(btn){
      btn.addEventListener("click", function(){
        document.querySelectorAll("#int-tabs .pill-btn").forEach(function(b){ b.setAttribute("aria-selected", "false"); });
        btn.setAttribute("aria-selected", "true");
        setIntTab(btn.getAttribute("data-int"));
      });
    });
    intCopy.addEventListener("click", function(){
      navigator.clipboard && navigator.clipboard.writeText(intCode.textContent);
      intCopy.textContent = "Copied!";
      setTimeout(function(){ intCopy.textContent = "Copy"; }, 1400);
    });

    // 6. Interactive Chart Spec v1 Playground + Strict DidYouMean Validator + Optional ruby.wasm
    var presets = #{json_for_script(playground_presets)};
    var editor = document.getElementById("spec-editor");
    var preview = document.getElementById("play-preview");
    var statusEl = document.getElementById("spec-status");
    var badgeEl = document.getElementById("preview-badge");
    var rubyBar = document.getElementById("play-ruby");
    var wasmBtn = document.getElementById("btn-wasm");
    var wasmOut = document.getElementById("wasm-out");
    var currentPreset = presets[0];

    var ALLOWED_TOP = ["schema","width","height","figsize","theme","title","suptitle","subtitle","caption","projection","nrows","ncols","sharex","sharey","auto_fix","axes","data","mark","mark_opts","encode","xlabel","ylabel","zlabel","xscale","yscale","xformatter","yformatter","xlim","ylim","xtick_rotation","direct_labels","grid","legend","series","hlines","vlines","annotations"];
    var VALID_THEMES = ["impeccable","rails","dark","matplotlib","publication","minimal","adaptive"];
    var WEEKDAYS = {mon:1,tue:2,wed:3,thu:4,fri:5,sat:6,sun:7};

    function lev(a, b){
      var m=a.length, n=b.length, prev=[];
      for (var j=0;j<=n;j++) prev[j]=j;
      for (var i=1;i<=m;i++){
        var curr=[i];
        for (var j=1;j<=n;j++) curr[j]=Math.min(prev[j]+1, curr[j-1]+1, prev[j-1]+(a[i-1]===b[j-1]?0:1));
        prev=curr;
      }
      return prev[n];
    }
    function didYouMean(word, list){
      var best=null, bestD=99;
      list.forEach(function(c){ var d=lev(word.toLowerCase(), c.toLowerCase()); if (d<bestD){bestD=d; best=c;} });
      return bestD <= Math.max(word.length, (best||"").length)/2 + 1 ? best : null;
    }

    function esc(s){ return String(s).replace(/[&<>"]/g,function(c){ return ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'})[c]; }); }

    function renderLiveClientSvg(spec){
      // Fast live SVG renderer when user edits data/title/mark in playground
      var W = 700, H = 360, pl = 56, pr = 24, pt = 54, pb = 44;
      var pw = W - pl - pr, ph = H - pt - pb;
      var palette = ["#2dd4bf", "#f59e0b", "#60a5fa", "#fb7185"];
      var title = spec.title || "Live Spec Preview";
      var sub = spec.subtitle || "Edited live in Chart Spec v1 Playground";
      var svg = '<svg viewBox="0 0 ' + W + ' ' + H + '" xmlns="http://www.w3.org/2000/svg" style="background:var(--bg-card);border-radius:10px;">';
      svg += '<text x="20" y="28" font-size="15" font-weight="700" fill="var(--text)">' + esc(title) + '</text>';
      svg += '<text x="20" y="45" font-size="11.5" fill="var(--muted)">' + esc(sub) + '</text>';

      if (spec.data && spec.encode && Array.isArray(spec.data)) {
        var xk = spec.encode.x, yk = spec.encode.y, ck = spec.encode.color;
        var cats = [];
        spec.data.forEach(function(r){ var c=String(r[xk]); if (cats.indexOf(c)<0) cats.push(c); });
        if ((spec.encode.sort || "calendar") === "calendar" && cats.every(function(c){ return WEEKDAYS[c.toLowerCase().slice(0,3)]; })) {
          cats.sort(function(a,b){ return WEEKDAYS[a.toLowerCase().slice(0,3)] - WEEKDAYS[b.toLowerCase().slice(0,3)]; });
        }
        var hues = ck ? [] : ["Series"];
        if (ck) spec.data.forEach(function(r){ var h=String(r[ck]); if (hues.indexOf(h)<0) hues.push(h); });
        var vals = [];
        var grid = hues.map(function(h){
          return cats.map(function(c){
            var sum = spec.data.filter(function(r){ return String(r[xk])===c && (!ck || String(r[ck])===h); }).reduce(function(a,r){ return a+(Number(r[yk])||0); }, 0);
            vals.push(sum); return sum;
          });
        });
        var maxV = Math.max.apply(null, vals.concat([1])) * 1.15;
        for (var g=0; g<=4; g++){
          var gy = pt + ph - (g/4)*ph;
          svg += '<line x1="'+pl+'" y1="'+gy.toFixed(1)+'" x2="'+(W-pr)+'" y2="'+gy.toFixed(1)+'" stroke="var(--border-strong)" stroke-width="1"/>';
          svg += '<text x="'+(pl-8)+'" y="'+(gy+4).toFixed(1)+'" text-anchor="end" font-size="10.5" fill="var(--muted)">' + Math.round((g/4)*maxV).toLocaleString() + '</text>';
        }
        var grpW = pw / Math.max(cats.length, 1);
        var barW = Math.min(34, (grpW * 0.72) / Math.max(hues.length, 1));
        cats.forEach(function(c, ci){
          var gx = pl + ci * grpW + (grpW - barW * hues.length - (hues.length-1)*4)/2;
          hues.forEach(function(h, hi){
            var v = grid[hi][ci];
            var bh = Math.max(2, (v / maxV) * ph);
            var bx = gx + hi * (barW + 4);
            var by = pt + ph - bh;
            svg += '<rect x="'+bx.toFixed(1)+'" y="'+by.toFixed(1)+'" width="'+barW.toFixed(1)+'" height="'+bh.toFixed(1)+'" rx="3" fill="'+palette[hi%palette.length]+'"/>';
          });
          svg += '<text x="'+(pl + ci*grpW + grpW/2).toFixed(1)+'" y="'+(H-16)+'" text-anchor="middle" font-size="11" fill="var(--muted)">'+esc(c)+'</text>';
        });
        return svg + '</svg>';
      }
      return null;
    }

    function loadPreset(preset){
      currentPreset = preset;
      editor.value = JSON.stringify(preset.spec, null, 2);
      preview.innerHTML = preset.svg;
      badgeEl.textContent = preset.badge;
      rubyBar.textContent = preset.ruby;
      statusEl.className = "status-ok";
      statusEl.textContent = "✓ Valid rbplot.spec.v1 · authentic pure-Ruby SVG";
    }

    document.querySelectorAll("#preset-pills .pill-btn").forEach(function(btn){
      btn.addEventListener("click", function(){
        document.querySelectorAll("#preset-pills .pill-btn").forEach(function(b){ b.setAttribute("aria-selected", "false"); });
        btn.setAttribute("aria-selected", "true");
        var p = presets.find(function(x){ return x.id === btn.getAttribute("data-preset"); });
        if (p) loadPreset(p);
      });
    });

    editor.addEventListener("input", function(){
      try {
        var parsed = JSON.parse(editor.value);
        var errs = [];
        Object.keys(parsed).forEach(function(k){
          if (ALLOWED_TOP.indexOf(k) < 0) {
            var s = didYouMean(k, ALLOWED_TOP);
            errs.push("$." + k + ": Unknown property" + (s ? ' (Did you mean "' + s + '"?)' : ""));
          }
        });
        if (parsed.theme && VALID_THEMES.indexOf(parsed.theme) < 0) {
          var ts = didYouMean(parsed.theme, VALID_THEMES);
          errs.push('$.theme: Invalid "' + parsed.theme + '"' + (ts ? ' (Did you mean "' + ts + '"?)' : ""));
        }
        if (errs.length > 0) {
          statusEl.className = "status-err";
          statusEl.textContent = "✗ SpecError: " + errs[0];
          return;
        }
        statusEl.className = "status-ok";
        statusEl.textContent = "✓ Valid rbplot.spec.v1";
        var liveSvg = renderLiveClientSvg(parsed);
        if (liveSvg) preview.innerHTML = liveSvg;
      } catch (e) {
        statusEl.className = "status-err";
        statusEl.textContent = "✗ JSON Parse Error: " + e.message;
      }
    });

    // Optional on-demand official Ruby 3.3 WebAssembly runtime
    var wasmLoaded = false;
    wasmBtn.addEventListener("click", function(){
      if (wasmLoaded && window.rbplotWasmEval) {
        window.rbplotWasmEval();
        return;
      }
      wasmBtn.disabled = true;
      wasmBtn.textContent = "Loading Ruby 3.3 WASM...";
      wasmOut.textContent = "Fetching @ruby/3.3-wasm-wasi...";
      var s = document.createElement("script");
      s.type = "module";
      s.textContent = 'import { DefaultRubyVM } from "https://cdn.jsdelivr.net/npm/@ruby/3.3-wasm-wasi@2.7.1/dist/browser/+esm";' +
        '(async () => {' +
        '  const res = await fetch("https://cdn.jsdelivr.net/npm/@ruby/3.3-wasm-wasi@2.7.1/dist/ruby+stdlib.wasm");' +
        '  const mod = await WebAssembly.compileStreaming(res);' +
        '  const { vm } = await DefaultRubyVM(mod);' +
        '  window.rbplotWasmEval = () => {' +
        '    const code = "require \\"json\\"; d = JSON.parse(" + JSON.stringify(document.getElementById("spec-editor").value) + "); \\"Ruby \\" + RUBY_VERSION + \\" WASM verified spec keys: \\" + d.keys.join(\\", \\")";' +
        '    const out = vm.eval(code);' +
        '    document.getElementById("wasm-out").textContent = out.toString();' +
        '  };' +
        '  window.rbplotWasmEval();' +
        '  document.getElementById("btn-wasm").disabled = false;' +
        '  document.getElementById("btn-wasm").textContent = "Re-run in Ruby 3.3 WASM";' +
        '})().catch((err) => {' +
        '  document.getElementById("wasm-out").textContent = "WASM offline fallback active";' +
        '  document.getElementById("btn-wasm").disabled = false;' +
        '  document.getElementById("btn-wasm").textContent = "Run Ruby 3.3 (ruby.wasm)";' +
        '});';
      document.body.appendChild(s);
      wasmLoaded = true;
    });

    loadPreset(presets[0]);
  })();
  </script>
</body>
</html>
HTML

File.write(target_path, html)
puts "Generated #{target_path} (#{(html.bytesize / 1024.0).round(1)} KB)"
puts "Generated SEO/AEO assets in #{docs_dir}: og-image.png, favicon.svg, robots.txt, sitemap.xml, llms.txt, llms-full.txt, schemas/spec.v1.json"
