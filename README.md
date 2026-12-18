# Rbplot — Better-Than-Matplotlib, Agent-Native Plotting for Ruby & Rails

[![CI](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml/badge.svg)](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml)
[![Live Showcase](https://img.shields.io/badge/docs-live%20gallery-0f766e)](https://pranavgarg.in/rbplot/)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.1-cc342d)](https://www.ruby-lang.org/)
[![Dependencies](https://img.shields.io/badge/runtime%20deps-0-15803d)](#one-command-install)

**`rbplot`** is a **zero-dependency, agent-native plotting library for Ruby & Rails** designed without legacy constraints to surpass Matplotlib in visual craft, interactivity, SaaS/ML chart breadth, and AI-agent ergonomics.

- **43+ pure-Ruby plot types**: Everything in Matplotlib + Seaborn (`FacetGrid`, `jointplot`, `pairplot`) + **Sankey flows, Squarified Treemaps, SaaS Cohort Retention triangles, Stephen Few Bullet charts, Latency Percentile Fan charts, ML ROC/PR curves with AUC fill, and Normalized Confusion Matrices**.
- **6 + 1 pluggable backends**: Pure-Ruby SVG 1.1 (including `:adaptive` light/dark CSS-variable mode), PDF 1.4, **2× Retina HiDPI RGBA PNG** (with international `€£₹¥μσ±` vector typography), **Plotly-grade Zero-CDN Interactive HTML** (nearest-point snapping tooltips, click-drag zoom/brush + `rbplot:brush` Turbo event, one-click CSV/SVG export), 2×4 Unicode Braille Terminal, Vector SceneGraph JSON, and optional native GR.
- **Built for an Agentic World**: Stateful MCP server (`rbplot mcp`) with 50-token surgical refinement (`rbplot_refine` & `fig.patch`), 15-check zero-vision-token visual audit (`fig.critique` & `fig.auto_fix!`), automatic CUSUM changepoint & anomaly storytelling (`fig.annotate_insights!`), declarative Chart Spec v1 + Draft 2020-12 JSON Schema, intent-driven `Rbplot.auto`, and deterministic structural + pixel snapshot diffing (`Rbplot.diff`).

No C extensions. No Node.js. No headless Chrome. Zero runtime gem dependencies — even on Ruby 3.4+.

---

## One-Command Install

**In any Rails app or Bundler project (works right now):**
```bash
bundle add rbplot --github pgtgrly/rbplot
```

**Via RubyGems (once published):**
```bash
gem install rbplot
```

---

## Why `rbplot` Beats Matplotlib in 2026

| Capability | Matplotlib | `rbplot` v0.2 |
|---|---|---|
| **Install footprint** | Python + NumPy + C/C++ wheels (~120 MB) | **1 pure-Ruby gem, 0 dependencies (< 200 KB)** |
| **Default aesthetics** | 2003 boxed frame, manual `tight_layout` | **Impeccable WCAG AA >= 4.5:1 themes + `:adaptive` dark/light CSS-var SVGs** |
| **Interactive web output** | Static PNG unless adding Plotly/Bokeh | **Zero-CDN snapping tooltips, drag-to-zoom/brush (`rbplot:brush`), legend toggles & CSV export** |
| **Executive & ML plots** | Needs seaborn + plotly + squarify + sklearn | **Native `sankey`, `treemap`, `cohort_heatmap`, `bullet`, `fan_chart`, `roc_curve`, `pr_curve`, `confusion_matrix`, `facet`** |
| **AI Agent Visual QA** | Blind without burning vision tokens | **`fig.critique` (15 geometric/WCAG/CVD checks in < 3ms) + `fig.auto_fix!`** |
| **Agent Iterative Edits** | Re-write & re-execute whole scripts | **Stateful MCP `rbplot_refine` + `fig.patch` (`highlight_series`, `set_theme`, `annotate_insights`)** |
| **Auto-Storytelling** | Manual text coordinate trial-and-error | **`fig.annotate_insights!` (peaks, `|z|` anomalies & CUSUM step-change changepoints) + auto WCAG `<desc>`** |
| **Rails / ActionMailer** | Out-of-process Python bridge | **Native Railtie: 28+ ERB/Turbo/Stream helpers + 2× Retina ActionMailer PNGs** |

---

## Quick Start

### 1. Imperative Ruby + Editorial Auto-Storytelling + 2× Retina PNG
```ruby
require "rbplot"

fig, ax = Rbplot.subplots(figsize: [8.2, 4.5], theme: :adaptive)
ax.title = "Net Monthly Recurring Revenue"
ax.area(%w[Jan Feb Mar Apr May Jun Jul Aug Sep Oct],
        [42_000, 44_500, 46_000, 48_200, 74_000, 78_500, 82_000, 128_000, 86_500, 91_200],
        smooth: true, label: "MRR")
ax.yformatter = :currency
ax.ylabel = "USD"

fig.annotate_insights!              # Auto-annotates CUSUM shift & statistical anomaly!
fig.auto_fix!                       # Zero-vision-token visual QA & repair
fig.save("mrr.svg")                 # Adaptive light/dark CSS-variable SVG
fig.save("mrr.html")                # Zero-CDN snapping tooltips + drag-zoom + CSV download
File.binwrite("mrr@2x.png", fig.to_png(scale: 2)) # Crisp 2x Retina pure-Ruby PNG
```

### 2. Surgical Refinement (`fig.patch`) & Editorial Spotlighting
```ruby
fig.patch([
  { op: :set_theme, theme: :dark },
  { op: :highlight_series, label: "Enterprise", color: "#2dd4bf", mute_others: true },
  { op: :add_hline, y: 100_000, label: "ARR Milestone" },
  { op: :annotate_insights }
])
```

### 3. Better-Than-Matplotlib Executive, SaaS, FacetGrid & ML Diagnostics
```ruby
# Multi-stage Sankey flow diagram
fig, ax = Rbplot.subplots(figsize: [8.4, 4.4])
ax.title = "Revenue Funnel & Retention Flow"
ax.sankey([
  ["Organic", "Trial", 420], ["Paid Ads", "Trial", 280],
  ["Trial", "Pro", 310], ["Trial", "Enterprise", 110], ["Trial", "Churned", 280]
])

# Squarified Treemap with automatic WCAG contrast labels
ax.treemap({ "Compute" => 420, "Storage" => 210, "CDN" => 135, "Observability" => 95, "Auth" => 48 })

# SaaS Cohort Retention Triangle
ax.cohort_heatmap({
  "Jan 2026" => { size: 480, values: [100, 76, 65, 58, 54] },
  "Feb 2026" => { size: 520, values: [100, 79, 68, 62] },
  "Mar 2026" => { size: 610, values: [100, 82, 72] }
})

# Small Multiples / FacetGrid
fig = Rbplot.facet(rows, col: :region, kind: :area, x: :month, y: :mrr, smooth: true, title: "MRR by Region")

# ML ROC Curve (with trapezoidal AUC) & Normalized Confusion Matrix
ax.roc_curve(y_true, y_score, label: "XGBoost v4")
ax.confusion_matrix([[84, 6, 2], [5, 79, 8], [1, 4, 91]], labels: %w[Low Med High], normalize: true)
```

### 4. Stateful Built-In MCP Server (3 Lines of JSON)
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
Exposes **8 JSON-Schema tools** (`rbplot_render`, **`rbplot_refine`** for 50-token stateful surgical edits, `rbplot_auto_plot`, `rbplot_critique`, `rbplot_describe`, **`rbplot_diff`**, `rbplot_spec_schema`, `rbplot_list_themes`) and 2 resources (`rbplot://llms.txt`, `rbplot://schema.json`).

### 5. Rails, Hotwire & ActionMailer (Zero Config via Railtie)
```erb
<%= rbplot_auto_chart @records, hue: :plan, interactive: true %>
<%= rbplot_sankey_chart @flows, title: "User Journey" %>
<%= rbplot_cohort_heatmap @cohorts, title: "Monthly Retention" %>
<%= rbplot_stream_chart "live-latency", @fan_fig, channel: "MetricsChannel" %>
<%= rbplot_email_image_tag @weekly_fig %> <%# 2x Retina PNG + auto WCAG alt-text! %>
```

---

## Documentation & Links
- **Live Interactive Gallery & Docs**: https://pranavgarg.in/rbplot/
- **Agent / LLM Reference**: [`llms.txt`](llms.txt)
- **Design System**: [`DESIGN.md`](DESIGN.md) | [`PRODUCT.md`](PRODUCT.md)
- **License**: [MIT](LICENSE)
