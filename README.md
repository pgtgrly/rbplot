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
- **Good defaults.** Themes meet WCAG AA contrast. Ticks land on 1/2/2.5/5 steps and
  date labels print only what changes ("Nov 18, 25, Dec 2"), in your time zone. Numbers
  read like a person wrote them (`57,500`, `₹12,34,567`, `1.5 MiB`). Text is measured with
  real font metrics, so labels never collide; `fig.polish!` applies editorial fixes.
- **Handles real data.** Lines are downsampled (LTTB or min/max envelopes), dense
  scatters are rasterized into one embedded image, and `ax.datashade` renders a million
  points in about a second. Grammar charts on ActiveRecord run their `GROUP BY` in the
  database. NaN, empty and extreme inputs never crash a backend.
- **One chart format for code and agents.** Every figure serializes to Chart Spec v1
  JSON and rebuilds pixel-identically with `Rbplot.from_spec`. Agents can edit charts with
  JSON Patch, write Vega-Lite instead, and get honesty checks from `fig.critique`. An MCP
  server (`rbplot mcp`) and `ruby_llm` tools are built in.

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

### Maps, statistics and networks

```ruby
ax.choropleth({ "Kerala" => 96, "Bihar" => 70, "IN-MH" => 84 }, map: :india, cmap: :blues)
ax.smooth(x, y)                                   # robust LOESS with a bootstrap band
ax.network([["api", "db"], ["web", "api"]], directed: true)
```

### PDF reports and Vega-Lite

```ruby
Rbplot.report(title: "Q4 review") { |r| r.text("Revenue grew 18%."); r.figure(fig); r.table(rows) }.save("q4.pdf")
fig = Rbplot.from_vega_lite(vega_lite_spec)      # and fig.to_vega_lite
```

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
| **Maps** | World, India and US boundaries (Natural Earth), choropleths, geographic scatter, your own GeoJSON |
| **Plot types (40+)** | line, step, area, scatter, bar/barh, grouped and stacked bars, histogram, box, violin, KDE, ECDF, errorbar, candlestick, heatmap, contour, hexbin, quiver, streamplot, ridgeline, pie/donut, waterfall, funnel, Sankey, treemap, cohort retention, bullet, fan chart, ROC/PR, confusion matrix, calendar heatmap, polar, 3D surface/wireframe/scatter, facets, joint and pair plots |
| **Outputs** | SVG (with an adaptive light/dark mode), PDF 1.4, PNG (2× Retina), interactive HTML (tooltips, zoom, keyboard navigation, data table view), Braille terminal, scene-graph JSON |
| **Data inputs** | Arrays, Hashes (`{ date => value }`), row Hashes, ActiveRecord relations and results, DuckDB results, Polars and Rover DataFrames, Numo::NArray |
| **Themes** | `:impeccable` (default), `:rails`, `:adaptive`, `:dark`, `:publication`, `:minimal`, `:matplotlib` |
| **Agent tooling** | MCP server, `ruby_llm` tools, OpenAI/Anthropic/Gemini tool schemas, JSON Patch edits, Vega-Lite in and out, visual and honesty critique, statistical descriptions and alt text, snapshot diffs, `rbplot from-python` |
| **Rails** | View helpers, `rails g rbplot:install`, ViewComponent and Phlex components, Turbo-driven zoom, dark-mode email images, PDF reports, CSP nonces |

## Development

```bash
bundle install
bundle exec rake test             # unit, golden-image, robustness and round-trip tests
bundle exec rake coverage         # line coverage for lib/ (CI requires 85%)
bundle exec rake golden:update    # re-record golden images after an intended visual change
BUNDLE_WITH=integrations bundle install   # optional: Numo, Polars, Railties integration tests
```

Guides: [dashboards](docs/guides/rails-dashboards.md), [emails](docs/guides/rails-emails.md),
[PDF reports](docs/guides/pdf-reports.md), [maps and networks](docs/guides/maps-and-networks.md).
Policies: [STABILITY.md](STABILITY.md), [SECURITY.md](SECURITY.md). Typed signatures:
[`sig/rbplot.rbs`](sig/rbplot.rbs).

See [ROADMAP.md](ROADMAP.md) for where the project is heading, and
[`llms.txt`](https://pranavgarg.in/rbplot/llms.txt) for a compact API reference aimed
at AI assistants.

## License

MIT. Built by [Pranav Garg](https://pranavgarg.in/).
