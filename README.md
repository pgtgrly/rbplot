# rbplot

[![CI](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml/badge.svg)](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml)
[![Docs & playground](https://img.shields.io/badge/docs-live%20playground-0f766e)](https://pranavgarg.in/rbplot/)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.1-cc342d)](https://www.ruby-lang.org/)
[![Runtime dependencies](https://img.shields.io/badge/runtime%20deps-0-15803d)](#install)

**Charts for Ruby and Rails, in pure Ruby.** One gem with no runtime dependencies renders
publication-quality SVG, PDF, PNG, interactive HTML and terminal charts. It needs no
Python, Node.js, headless browser or ImageMagick.

```ruby
require "rbplot"

fig, ax = Rbplot.subplots
ax.title = "Weekly signups"
ax.bar(%w[Mon Tue Wed Thu Fri], [120, 165, 218, 190, 284], show_values: true)
fig.save("signups.svg")   # or .pdf / .png / .html / .txt
```

Gallery, live playground and cross-filter demo: **https://pranavgarg.in/rbplot/**

## Why rbplot

- **Works where Ruby runs.** Render charts in a Rails view, a background job, an
  ActionMailer email, a PDF report, IRuby, or `rails console`. Output is deterministic,
  so screenshots and snapshot tests stay stable.
- **Good defaults.** Themes meet WCAG AA contrast. Ticks land on 1/2/2.5/5 steps
  (Wilkinson's algorithm) and date axes tick on midnights, Mondays and month starts.
  Scatter labels are placed without overlaps, and long weekday or month categories
  sort in calendar order.
- **Handles real data.** Lines are LTTB-downsampled automatically, and dense scatter
  layers are rasterized into a single embedded image. A 100,000-point scatter is a
  ~20 KB SVG that renders in about a second. NaN, empty and extreme inputs render or
  fail with a clear `InvalidDataError`; they never crash a backend.
- **One chart format for code and agents.** Every figure serializes to Chart Spec v1
  JSON and rebuilds pixel-identically with `Rbplot.from_spec`, whether you built it with
  the object API, pyplot, the grammar or facets. An MCP server (`rbplot mcp`) and
  `ruby_llm` tools let AI agents render, critique and refine charts.

## Install

```bash
bundle add rbplot --github pgtgrly/rbplot   # Bundler / Rails
gem install rbplot                          # once published to RubyGems
```

Rails apps can then run `rails generate rbplot:install` to add an initializer (default
theme) and, with Stimulus, a controller that turns drag-to-zoom into Turbo navigation.

## Examples

### Object API (Matplotlib-style)

```ruby
fig, (left, right) = Rbplot.subplots(1, 2, figsize: [10, 4], sharey: true)
left.plot(dates, mrr, label: "MRR")
left.axhline(50_000, label: "Target")
right.scatter(seats, mrr, c: churn, cmap: :viridis, point_labels: names, repel: true)
File.binwrite("report@2x.png", fig.to_png(scale: 2))
```

### Grammar of graphics, straight from ActiveRecord, DuckDB or Polars

```ruby
Rbplot.grammar(Order.select(:day, :tier, :total), title: "Revenue by weekday")
      .mark(:bar)
      .encode(x: :day, y: :total, color: :tier, aggregate: :sum, sort: :calendar, yformatter: :currency)
      .to_figure
      .save("revenue.svg")
```

### Rails views and email

```erb
<%= rbplot_line_chart(User.group_by_day(:created_at).count, title: "Daily signups") %>
<%= rbplot_interactive_chart { |fig, ax| ax.plot(@dates, @values) } %>
<%= rbplot_email_image_tag(@weekly_report, scale: 2) %>   <%# PNG with alt text %>
```

### Cross-filtering dashboard (no JavaScript build, no CDN)

```ruby
Rbplot.dashboard(rows, title: "Revenue") do |d|
  d.filter(:tier)
  d.kpi("Total MRR", :mrr, agg: :sum, format: :currency)
  d.bar(x: :region, y: :mrr)
  d.line(x: :month, y: :mrr)
end.save("dashboard.html")
```

### Chart Spec v1 (JSON)

```ruby
spec = fig.to_spec                 # plain Hash, JSON-safe
same = Rbplot.from_spec(spec)      # pixel-identical figure
Rbplot.validate_spec(spec)         # unknown keys get "did you mean" suggestions
```

Spec series use the Ruby method's own parameter names (`{ "type": "bar", "x": [...],
"y": [...], "show_values": true }`), so anything the Ruby API accepts can be written as
JSON. The JSON Schema is at
[schemas/spec.v1.json](https://pranavgarg.in/rbplot/schemas/spec.v1.json).

### Notebooks

Figures, grammar charts and dashboards display inline in IRuby/Jupyter. You get
interactive HTML, with SVG and alt-text fallbacks.

### AI agents

```json
{ "mcpServers": { "rbplot": { "command": "rbplot", "args": ["mcp"] } } }
```

```ruby
RubyLLM.chat.with_tools(*Rbplot.ruby_llm_tools).ask("Plot monthly MRR and highlight Q4")
```

## What's included

| | |
|---|---|
| **Plot types (40+)** | line, step, area, scatter, bar/barh, grouped and stacked bars, histogram, box, violin, KDE, ECDF, errorbar, candlestick, heatmap, contour, hexbin, quiver, streamplot, ridgeline, pie/donut, waterfall, funnel, Sankey, treemap, cohort retention, bullet, fan chart, ROC/PR, confusion matrix, calendar heatmap, polar, 3D surface/wireframe/scatter, facets, joint and pair plots |
| **Outputs** | SVG (with an adaptive light/dark mode), PDF 1.4, PNG (2× Retina), interactive HTML (tooltips, zoom, keyboard navigation, data table view), Braille terminal, scene-graph JSON |
| **Data inputs** | Arrays, Hashes (`{ date => value }`), row Hashes, ActiveRecord relations and results, DuckDB results, Polars and Rover DataFrames, Numo::NArray |
| **Themes** | `:impeccable` (default), `:rails`, `:adaptive`, `:dark`, `:publication`, `:minimal`, `:matplotlib` |
| **Agent tooling** | MCP server, `ruby_llm` tools, OpenAI/Anthropic/Gemini tool schemas, 15-check visual critique, statistical descriptions and alt text, snapshot diffs |

## Development

```bash
bundle install
bundle exec rake test             # unit, golden-image, robustness and round-trip tests
bundle exec rake coverage         # line coverage for lib/ (CI requires 85%)
bundle exec rake golden:update    # re-record golden images after an intended visual change
BUNDLE_WITH=integrations bundle install   # optional: Numo, Polars, Railties integration tests
```

See [ROADMAP.md](ROADMAP.md) for where the project is heading, and
[`llms.txt`](https://pranavgarg.in/rbplot/llms.txt) for a compact API reference aimed
at AI assistants.

## License

MIT. Built by [Pranav Garg](https://pranavgarg.in/).
