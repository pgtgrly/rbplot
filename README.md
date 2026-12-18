# Rbplot — Agent-Native, Matplotlib-Grade Plotting for Ruby & Rails

[![CI](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml/badge.svg)](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml)
[![Docs](https://img.shields.io/badge/docs-live%20gallery-0f766e)](https://pgtgrly.github.io/rbplot/)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.1-cc342d)](https://www.ruby-lang.org/)
[![Dependencies](https://img.shields.io/badge/runtime%20deps-0-15803d)](#one-command-install)

**`rbplot`** is a **state-of-the-art, zero-dependency plotting library for Ruby, Rails, and AI agents**. It pairs full Matplotlib-grade scientific, statistical, SaaS, polar, and 3D plotting across **6 pure-Ruby backends** with an **agent-native runtime**: declarative Chart Spec v1 + JSON Schema, zero-vision-token visual QA (`fig.critique` & `fig.auto_fix!`), deterministic statistical readback (`fig.describe`), intent-driven auto-charting (`Rbplot.auto`), visual regression diffing (`Rbplot.diff`), universal LLM tool definitions, and a **built-in zero-dependency MCP server (`rbplot mcp`)**.

No C extensions. No Node.js. No headless Chrome. No runtime gem dependencies.

---

## One-Command Install

**In any Rails app or Bundler project (works right now):**
```bash
bundle add rbplot --github pgtgrly/rbplot
```

**Or via RubyGems (once published):**
```bash
gem install rbplot
```

Instantly unlocks:
- `require "rbplot"` (Ruby API + Matplotlib-style `Rbplot::Pyplot` + Seaborn-style `jointplot`/`pairplot`)
- **Rails Railtie** auto-loading 20+ ActionView, Hotwire/Turbo, ActionMailer, and ActionController helpers
- **`rbplot` CLI** (`rbplot demo`, `rbplot plot data.csv`, `rbplot render spec.json`, `rbplot audit`)
- **`rbplot mcp`** — local zero-dependency **MCP JSON-RPC 2.0 stdio server** for Claude Code, Claude Desktop, Cursor, Windsurf, and Antigravity

---

## Why `rbplot` Is SOTA for an Agentic World

Traditional plotting libraries were designed before AI agents existed: agents hallucinate imperative APIs, cannot verify whether labels collide or bars truncate zero without burning vision tokens, and cannot read back statistical trends from generated images. **`rbplot` solves all five natively in pure Ruby:**

| Agentic Capability | API / Command | What It Solves |
|---|---|---|
| **Built-in MCP Server** | `rbplot mcp` | 3-line JSON config gives any coding agent live PNG chart rendering, visual critique, auto-charting, and `llms.txt` resources with zero latency |
| **Declarative Spec + JSON Schema** | `Rbplot.from_spec` / `Rbplot.spec_schema` / `fig.to_spec` | Draft 2020-12 schema for 0% hallucination structured outputs + `DidYouMean` self-healing validation errors |
| **Zero-Vision-Token Visual QA** | `fig.critique` & `fig.auto_fix!` | Runs a < 3ms `SceneGraphBackend` pass checking 12 craft rules (AABB text collisions, canvas overflow, WCAG 2.1 AA contrast, OKLab colorblind separability, bar zero-baseline integrity, scatter overplotting, LTTB density) and auto-repairs issues deterministically |
| **Agent-Readable Insights & Alt-Text** | `fig.describe` & `fig.scene_graph` | Deterministic peaks, troughs, trends, % change, Pearson `r`, outliers, exact vector bounding boxes, and automatic WCAG `<desc>` alt-text on every SVG |
| **Intent-Driven Auto-Charting** | `Rbplot.auto(data)` | Profiles raw Ruby Hashes, CSV, JSON, ActiveRecord, or Polars data -> picks optimal chart, currency/percent formatters, extrema callouts, and `fig.auto_rationale` |
| **Deterministic Snapshot Diff** | `Rbplot.diff(fig_a, fig_b, pixel: true)` | Structural SceneGraph diff + pure-Ruby RGBA pixel-level diff for agent/CI visual regression tests |
| **Universal Tool Schemas** | `Rbplot.tool_definitions(format: :openai \| :anthropic \| :gemini \| :mcp)` | Drop `rbplot` directly into Rails AI copilots (`ruby_llm`, `anthropic`, `ruby-openai`, LangChainRB) in 1 line |

---

## Quick Start

### 1. Imperative Matplotlib-Style Ruby API
```ruby
require "rbplot"

fig, ax = Rbplot.subplots(1, 1, figsize: [8.0, 4.6], theme: :impeccable)
ax.title = "Net Revenue Expansion"
ax.subtitle = "Monotone cubic spline + Impeccable warm alabaster typography"
ax.area(%w[Jan Feb Mar Apr May Jun], [42_000, 51_200, 58_000, 69_400, 81_200, 96_500], smooth: true, label: "ARR")
ax.yformatter = :currency
ax.ylabel = "USD"

fig.auto_fix!                  # Zero-vision-token craft verification & repair
puts fig.describe.alt_text     # Deterministic statistical readback
fig.save("revenue.svg")        # Pure-Ruby SVG 1.1
fig.save("revenue.png")        # Pure-Ruby RGBA PNG (ActionMailer / Slack ready)
fig.save("revenue.pdf")        # Pure-Ruby vector PDF 1.4
fig.save("revenue.html")       # Zero-CDN interactive crosshair + legend toggles
puts fig.to_terminal           # Unicode Braille + 24-bit ANSI Truecolor
```

### 2. Intent-Driven Auto-Charting (`Rbplot.auto`)
```ruby
rows = [
  { month: "2026-01-01", mrr_usd: 42_000, plan: "Pro" },
  { month: "2026-02-01", mrr_usd: 54_000, plan: "Pro" },
  { month: "2026-03-01", mrr_usd: 71_500, plan: "Pro" }
]

fig = Rbplot.auto(rows, hue: :plan, title: "MRR Trajectory")
puts fig.auto_rationale
# => ["Selected multi-series time-series line chart grouped by `plan` with direct end-of-line labels."]
```

### 3. Declarative Chart Spec v1 (for Structured LLM Outputs)
```ruby
fig = Rbplot.from_spec({
  theme: "dark",
  title: "Q4 Conversion Funnel",
  auto_fix: true,
  series: [
    {
      type: "funnel",
      values: { "Visits" => 48_000, "Signups" => 9_600, "Activated" => 3_840, "Paid" => 1_280 }
    }
  ]
})

report = fig.critique
puts "#{report.score}/100 (#{report.grade})"
```

### 4. Built-in MCP Server (3 Lines of JSON)
Add to Claude Desktop, Claude Code, Cursor, Windsurf, or Antigravity MCP config:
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
Exposes 6 JSON-Schema tools (`rbplot_render` returning live PNG image blocks + audit + stats, `rbplot_auto_plot`, `rbplot_critique`, `rbplot_describe`, `rbplot_spec_schema`, `rbplot_list_themes`) and 2 resources (`rbplot://llms.txt`, `rbplot://schema.json`).

### 5. Rails & Hotwire Integration (Zero Config via Railtie)
```erb
<%= rbplot_area_chart Order.group_by_day(:created_at).sum(:total),
      title: "Daily Revenue", yformatter: :currency, smooth: true %>

<%= rbplot_interactive_chart(@metrics_fig) %>
<%= rbplot_email_image_tag(@weekly_digest_fig, alt: @weekly_digest_fig.describe.alt_text) %>
```
And in any Rails controller:
```ruby
send_rbplot_pdf(fig, filename: "board_report.pdf")
send_rbplot_png(fig, filename: "chart.png")
```

### 6. CLI Commands
```bash
rbplot demo ./demo_charts                   # Multi-backend gallery + live Braille + audit
rbplot plot metrics.csv -o chart.svg --audit --describe
rbplot render spec.json --fix -o chart.png
rbplot audit spec.json                      # Exits 1 on visual errors (CI-ready!)
rbplot schema                               # Prints Chart Spec v1 JSON Schema
rbplot mcp                                  # Starts stdio MCP server
```

---

## Plot Catalog (35+ Pure-Ruby Types) & 6 Backends

- **2D & Categorical**: `plot` (with `smooth:` monotone cubic splines & `downsample: :lttb` handling 100k points in ~0.13s), `step`, `area` / `fill_between` (editorial vertical fade gradients), `fill`, `scatter`, `bar`, `barh`, `grouped_bar`, `stacked_bar`, `stacked_bar_z`, `stem`, `errorbar`, `candlestick`, `broken_barh`, `pie` / donut
- **Statistical & Scientific**: `hist`, `boxplot`, `violinplot`, `kde` (Silverman Gaussian), `rug`, `ecdf`, `regplot` (OLS + 95% Student-t CI + R²), `ridgeline`, `heatmap` / `imshow`, `contour`, `contourf` (saddle-free Marching Squares), `hexbin`, `quiver`, `streamplot` (RK4), `Rbplot.jointplot`, `Rbplot.pairplot`
- **SaaS & Executive**: `waterfall`, `calendar_heatmap`, `funnel`, `Rbplot.sparkline`
- **Polar, 3D & Animation**: `projection: :polar`, `projection: :"3d"` (`plot_surface` with Lambertian shading, `plot_wireframe`, `plot3d`, `scatter3d`), `Rbplot.animate` (pure-Ruby CSS `@keyframes` SVG + spec-compliant GIF89a LZW!)
- **6 + 1 Pluggable Backends**: `:svg`, `:pdf`, `:png` (with anti-aliased vector typography), `:html` (zero-CDN interactive), `:terminal` (2×4 Unicode Braille + 24-bit ANSI), `:scene_graph` (vector geometry JSON), and optional `:gr` (native `gr` gem)
- **6 WCAG AA Verified Themes**: `:impeccable` (default), `:rails`, `:dark`, `:matplotlib`, `:publication` (Okabe-Ito), `:minimal` — plus OKLCH color ramps & Viénot/Machado colorblind CVD simulation (`Color.simulate_cvd`, `Color.delta_e`, `Color.cvd_safe_palette?`).

---

## Documentation & Links

- **Live Interactive Showcase & Docs**: https://pgtgrly.github.io/rbplot/
- **LLM Quick Reference**: [`llms.txt`](llms.txt)
- **Design System & Visual Craft**: [`DESIGN.md`](DESIGN.md) | [`PRODUCT.md`](PRODUCT.md)
- **License**: [MIT](LICENSE)
