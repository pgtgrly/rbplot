# rbplot — Better-Than-Matplotlib, Agent-Native Plotting for Ruby & Rails

[![CI](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml/badge.svg)](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml)
[![Live Showcase & Playground](https://img.shields.io/badge/docs-live%20playground-0f766e)](https://pranavgarg.in/rbplot/)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.1-cc342d)](https://www.ruby-lang.org/)
[![Dependencies](https://img.shields.io/badge/runtime%20deps-0-15803d)](#one-command-install)

**`rbplot`** is a **zero-dependency, agent-native plotting library for Ruby & Rails** designed without legacy constraints to surpass Matplotlib in visual craft, interactivity, SaaS/ML breadth, accessibility, and AI-agent ergonomics.

- **43+ pure-Ruby plot types**: Everything in Matplotlib + Seaborn (`FacetGrid`, `jointplot`, `pairplot`) + **Sankey flows, Squarified Treemaps, SaaS Cohort Retention triangles, Stephen Few Bullet charts, Latency Percentile Fan charts, ML ROC/PR curves with AUC fill, and Normalized Confusion Matrices**.
- **2026 Research-Backed SOTA**: Explicit **Channel-Based Grammar of Graphics** (`Rbplot.grammar` + `data`/`mark`/`encode` specs) with automatic **Calendar/Natural Category Sorting** (`Mon..Sun`, `Jan..Dec`, `Q1..Q4`), **strict unknown-key rejection** with `DidYouMean` diagnostics, **`fig.resolved_spec`**, a **Calibrated No-Revision Gate**, and pure-Ruby **`ggrepel` 2D force-directed label repulsion** with hairline leader lines.
- **6 + 1 pluggable backends**: Pure-Ruby SVG 1.1 (`:adaptive` light/dark CSS-variable mode), Vector PDF 1.4, **2× Retina HiDPI RGBA PNG** (`€£₹¥μσ±` typography), **Chartability / Data Navigator Interactive HTML** (snapping tooltips, drag-zoom/brush `rbplot:brush`, keyboard `←/→/↑/↓` stepping, `aria-live` readouts, `T` accessible `<table>` view, CSV/SVG export), **Mosaic-style Cross-Filtering Dashboards (`Rbplot.dashboard`)**, 2×4 Unicode Braille Terminal, Vector SceneGraph JSON, and optional GR.
- **Official MCP Apps (SEP-1865) + `ruby_llm` v2**: Built-in stdio MCP server (`rbplot mcp`) speaking **MCP `2026-07-28` (`server/discover`)** and serving live interactive **`ui://rbplot/viewer`** (`text/html;profile=mcp-app`) widgets inside Claude, ChatGPT, Cursor, and VS Code Copilot — plus `Rbplot.ruby_llm_tools`, DuckDB/ActiveRecord/Polars bridges, 15-check zero-vision-token `fig.critique`, and CUSUM `fig.annotate_insights!`.

No C extensions. No Python. No Node.js. No headless Chrome. **Zero runtime gem dependencies** — verified on Ruby 3.1, 3.2, 3.3, and 3.4+.

Live Gallery, Cross-Filter Demo & Playground: **[https://pranavgarg.in/rbplot/](https://pranavgarg.in/rbplot/)**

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

## Why `rbplot` v0.3 Beats Matplotlib

| Capability | Matplotlib | `rbplot` v0.3 |
|---|---|---|
| **Install footprint** | Python + NumPy + C/C++ wheels (~120 MB) | **1 pure-Ruby gem, 0 dependencies (< 220 KB)** |
| **Default aesthetics** | 2003 boxed frame, manual `tight_layout` | **WCAG AA >= 4.5:1 themes + `:adaptive` dark/light CSS-var SVGs** |
| **Label collision physics** | External `adjustText` plugin | **Built-in pure-Ruby `ggrepel` 2D force repulsion + leader lines** |
| **Calendar / natural order** | Manual categorical ordering | **Automatic `Mon..Sun`, `Jan..Dec`, `Q1..Q4` sorting** |
| **Interactive web & a11y** | Static PNG unless adding Plotly/Bokeh | **Zero-CDN snapping tooltips, brush-zoom, keyboard nav (`←/→/T`), semantic `<table>`** |
| **Cross-filter dashboards** | Separate Dash / Streamlit server | **Zero-CDN client-side `Rbplot.dashboard` (< 2ms updates)** |
| **Official MCP Apps & QA** | Blind without burning vision tokens | **`ui://rbplot/viewer` (SEP-1865), `server/discover`, `rbplot_refine`, 15-check QA + No-Revision Gate** |
| **Rails / Data ecosystem** | Out-of-process Python bridge | **Native Railtie (29+ helpers), ActiveRecord, DuckDB, Polars, Rover, `ruby_llm` v2** |

---

## Quick Start

### 1. Channel-Based Grammar + Calendar Auto-Sorting + DuckDB / ActiveRecord
```ruby
require "rbplot"

# Pass Array<Hash>, ActiveRecord::Relation, ActiveRecord::Result, DuckDB::Result, or Polars/Rover!
rows = [
  { day: "Fri", tier: "Pro", rev: 42_000 },
  { day: "Mon", tier: "Pro", rev: 28_000 },
  { day: "Wed", tier: "Pro", rev: 35_000 },
  { day: "Fri", tier: "Enterprise", rev: 91_000 },
  { day: "Mon", tier: "Enterprise", rev: 64_000 },
  { day: "Wed", tier: "Enterprise", rev: 78_000 }
]

fig = Rbplot.grammar(rows, title: "Weekday Revenue by Tier", theme: :adaptive)
            .mark(:bar)
            .encode(x: :day, y: :rev, color: :tier, sort: :calendar, aggregate: :sum, yformatter: :currency)
            .to_figure
fig.save("weekday_revenue.svg")
```

### 2. Pure-Ruby `ggrepel` 2D Force-Directed Scatter Labels
```ruby
fig, ax = Rbplot.subplots(figsize: [7.8, 4.4], theme: :impeccable)
ax.title = "Engine Latency vs Throughput"
ax.scatter(throughputs, latencies, point_labels: engine_names, repel: true, s: 5.5)
File.binwrite("benchmark@2x.png", fig.to_png(scale: 2)) # 2x Retina pure-Ruby PNG
```

### 3. Zero-CDN Mosaic-Style Cross-Filtering Dashboard
```ruby
dash = Rbplot.dashboard(cohorts, title: "Revenue Command Center", theme: :adaptive) do |d|
  d.filter(:tier, label: "Plan")
  d.kpi("Total MRR", :mrr, agg: :sum, format: :currency)
  d.bar(x: :region, y: :mrr, title: "MRR by Region", format: :currency)
  d.line(x: :month, y: :mrr, title: "Monthly MRR", format: :currency)
  d.scatter(x: :seats, y: :mrr, color: :tier, span: 2)
  d.table(columns: %i[month region tier seats mrr], limit: 10)
end
dash.save("dashboard.html")
```

### 4. Official MCP Apps (SEP-1865) & `ruby_llm` v2.0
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
```ruby
# Native RubyLLM v2.0 tool bridge
chat = RubyLLM.chat(model: "claude-sonnet-4")
              .with_tools(*Rbplot.ruby_llm_tools)
chat.ask("Plot monthly MRR from these rows, check WCAG contrast, and highlight Q4.")
```

### 5. Rails 8, Hotwire & ActionMailer (Zero Config via Railtie)
```erb
<%= rbplot_dashboard(@cohorts, title: "Live Revenue", theme: :adaptive) do |d|
  d.filter(:tier)
  d.bar(x: :region, y: :mrr, format: :currency)
  d.line(x: :month, y: :mrr, format: :currency)
end %>

<%= rbplot_sankey_chart(@funnel_flows, title: "Acquisition Flow") %>
<%= rbplot_email_image_tag(@report_figure, scale: 2) %> <%# 2x Retina PNG + auto WCAG alt-text %>
```

---

## Documentation & Agent Resources

- **Live Gallery, Cross-Filter Demo & Spec Playground**: [https://pranavgarg.in/rbplot/](https://pranavgarg.in/rbplot/)
- **LLM Quick Reference (`llms.txt`)**: [https://pranavgarg.in/rbplot/llms.txt](https://pranavgarg.in/rbplot/llms.txt)
- **Full LLM Reference (`llms-full.txt`)**: [https://pranavgarg.in/rbplot/llms-full.txt](https://pranavgarg.in/rbplot/llms-full.txt)
- **Chart Spec v1 JSON Schema**: [https://pranavgarg.in/rbplot/schemas/spec.v1.json](https://pranavgarg.in/rbplot/schemas/spec.v1.json)

## License

MIT License. Built by [Pranav Garg](https://pranavgarg.in/).
