# rbplot

[![CI](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml/badge.svg)](https://github.com/pgtgrly/rbplot/actions/workflows/ci.yml)
[![Docs & playground](https://img.shields.io/badge/docs-live%20playground-0f766e)](https://pranavgarg.in/rbplot/)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.1-cc342d)](https://www.ruby-lang.org/)
[![Runtime dependencies](https://img.shields.io/badge/runtime%20deps-0-15803d)](#install)

**Charts in Ruby, drawn by Ruby.** One gem with no runtime dependencies renders SVG, PNG,
PDF (including PDF/A and accessible tagged PDF), interactive HTML, WebGL and terminal charts.
It needs no Python, Node.js, headless browser or ImageMagick.

```ruby
require "rbplot"

fig, ax = Rbplot.subplots
ax.title = "Weekly signups"
ax.bar(%w[Mon Tue Wed Thu Fri], [120, 165, 218, 190, 284], show_values: true)
fig.save("signups.svg")   # or .pdf / .png / .html / .txt
```

Docs, a 100-recipe cookbook you can edit in the browser, and a live playground:
**https://pranavgarg.in/rbplot/**

## What it is for

- **Server-side charts in Rails.** View helpers, emails with dark-mode images, PDF reports,
  background jobs. Chartkick's helpers (`line_chart`, `column_chart`...) work as a drop-in,
  drawn on the server with no JavaScript.
- **Files that last.** PNG rendered in pure Ruby, so the same chart gives the same pixels
  on every machine; PDF/A-2b and PDF/UA-1 checked with veraPDF.
- **Charts you can trust.** `fig.lint` flags what misleads (cropped baselines, hidden missing
  values, mixed units, personal data in labels, poor contrast) and works on Vega-Lite specs
  from other tools too. `fig.verify` checks that every value was drawn and every bar is to
  scale, and says which checks are exhaustive and which are judgement calls.
- **One chart format for code and agents.** Every figure serializes to Chart Spec v1 JSON
  and rebuilds exactly with `Rbplot.from_spec`. An MCP server (`rbplot mcp`) gives agents
  18 tools: render, lint, verify, inspect the drawn geometry, patch, and undo.

It also does a lot beyond that core, from maps to WebGL to two dozen design styles. Those
parts are marked **experimental** in [STABILITY.md](STABILITY.md) where their API may still
change.

## Good to know

- **Complex scripts need HarfBuzz.** Devanagari, Tamil, Bengali, Arabic, Thai and similar
  scripts are shaped with the system HarfBuzz library (loaded through Fiddle, nothing to
  compile; `apt install libharfbuzz0b`, `brew install harfbuzz`). Without it those labels are
  drawn letter by letter and will look wrong; rbplot warns once. Latin, Greek, Cyrillic and
  CJK text needs nothing extra. PNG and PDF use installed TrueType fonts for these scripts.
- **PNG is pure Ruby by default.** `fig.to_png(native: true)` hands the work to
  `rsvg-convert` if you have it; it is faster for very large images but may differ by a
  pixel between machines. `fig.to_png(transparent: true)` leaves the background clear.
- **Large data.** Scatters over 50,000 points are drawn as a density image, and lines over
  100,000 points keep a min/max envelope at pixel resolution, so a million points render in
  well under a second. The alt text says so. Opt out with `aggregate: false`.

## Install

```bash
bundle add rbplot --github pgtgrly/rbplot   # Bundler / Rails
gem install rbplot                          # once published to RubyGems
```

The `rbplot` gem is the core: every chart type except maps, all backends, Chart Spec,
the MCP server and the Rails helpers, still with zero runtime dependencies. Three optional
gems, released with the same version, add the rest; put them in the Gemfile and rbplot
loads them on first use: `rbplot-maps` (choropleths, geo scatter and hexbin, dot density,
cartograms, map tiles and `Rbplot::Geo`), `rbplot-admin` (ActiveAdmin, Avo, Administrate
and Blazer adapters) and `rbplot-native` (a C accelerator; same pictures, faster).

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
ax.choropleth(literacy, map: :india, worldview: :ind)   # India's official boundaries
ax.choropleth(values, map: "districts.shp", key: "DISTRICT")  # shapefiles work directly
ax.smooth(x, y)                                   # robust LOESS with a bootstrap band
ax.network([["api", "db"], ["web", "api"]], directed: true)
```

Disputed borders follow Natural Earth's de facto view unless you pick one of 33 national
worldviews (`worldview: :ind`, or `Rbplot.configure { |c| c.worldview = :ind }`). More detail
is a one-time download: `rbplot maps install medium`, then `detail: :medium`.

### Millions of points in the browser

```ruby
fig, ax = Rbplot.subplots
ax.scatter(xs, ys, alpha: 0.2, size: 1.5)    # 1,000,000 points, all of them
html = fig.to_webgl_html                     # WebGL2; wheel to zoom, drag to pan, axes re-tick
```

Add `gem "rbplot-native"` (C, optional) and datashading, dense scatters, LTTB, KDE and
network layouts run 2-20x faster. The output is bit-for-bit what the Ruby code produces;
CI runs the whole suite, golden images included, against both.

### Admin panels and BI

```ruby
# ActiveAdmin dashboard (Arbre)
panel("Orders") { rbplot Order.group_by_day(:created_at).count, title: "Orders per day" }

# Avo resource
field :sales, as: :rbplot_chart, chart: :bar do record.sales_by_month end

# Administrate dashboard
sales: Field::RbplotChart.with_options(getter: ->(f) { f.resource.sales_by_month })

# Blazer: chart a saved query for an email or PDF
Rbplot::Admin::Blazer.figure(Blazer::Query.find(42)).to_png
```

`Rbplot::Admin.chart(anything_sql_shaped)` picks the chart the way Blazer does (time and
numbers make a line, text and numbers make bars, latitude/longitude make a map) and
switches to WebGL for large results.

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
| **Maps** | World, India and US boundaries (Natural Earth), 33 national worldviews including India's official map, choropleths, hexbin and dot-density maps, Dorling and non-contiguous cartograms, slippy-map tiles in the widgets, your own GeoJSON or shapefiles, optional medium-detail pack |
| **Plot types (40+)** | line, step, area, scatter, bar/barh, grouped and stacked bars, histogram, box, violin, KDE, ECDF, errorbar, candlestick, heatmap, contour, hexbin, quiver, streamplot, ridgeline, pie/donut, waterfall, funnel, Sankey, treemap, cohort retention, bullet, fan chart, ROC/PR, confusion matrix, calendar heatmap, polar, 3D surface/wireframe/scatter, facets, joint and pair plots, and model plots (coefficients, forest, Kaplan-Meier, Q-Q, Bland-Altman, Holt-Winters forecasts, anomalies) |
| **Outputs** | SVG (with an adaptive light/dark mode and a streaming writer), PDF with PDF/A-2b, PDF/UA-1 and CMYK, PNG (2× Retina), interactive HTML (tooltips, zoom, keyboard navigation, data table view), WebGL HTML for millions of points with live appends and linked brushing, Braille terminal, scene-graph JSON, scrollytelling stories; `@rbplot/wasm` renders specs in Node and the browser |
| **Data inputs** | Arrays, Hashes (`{ date => value }`), row Hashes, ActiveRecord relations and results (histograms, box plots and datashading run in SQL), DuckDB results, Polars and Rover DataFrames (`df.rbplot.line(...)`), Numo::NArray, ruby-units and Unitwise quantities |
| **Themes and styles** | `:impeccable` (default), `:rails`, `:adaptive` (follows the reader's light/dark setting), `:dark`, `:publication`, `:minimal`, `:matplotlib`; 24 design styles from `:brutalist`, `:punk` and `:boho` to `:swiss`, `:risograph` and `:wabi_sabi`, with outlines, shadows, hatching and textures; or your own from design tokens, CSS variables or Tailwind (`Theme.from_tokens`) |
| **Checks** | `fig.lint` / `Rbplot::Critic` across nine layers, `fig.verify` manifest, `fig.receipt!` footer, `fig.redact!` for personal data, chart history (`commit`, `undo`, `.rbplot` files), `Rbplot.recommend` with reasons |
| **New chart forms** | revision (vintage) charts, before/after deltas, rank probabilities, evidence bars, price-volume-mix driver bridges, lens bars, agent traces, word-scale charts inside sentences (`Rbplot.sentence`) |
| **Agent tooling** | MCP server (with your app's named charts as resources), `ruby_llm` tools, OpenAI/Anthropic/Gemini tool schemas, JSON Patch edits, Vega-Lite in and out, `fig.ask` questions answered from the data, specs embedded in SVG and PNG, chart-from-screenshot with Claude, visual and honesty critique, `rbplot audit` GitHub Action, `rbplot from-python` |
| **Rails** | View helpers with data-keyed caching, `rails g rbplot:install`, `rbplot:dashboard` and `rbplot:digest` generators, live charts over Turbo Streams, ViewComponent and Phlex components, dark-mode email images, PDF reports (in parallel), ActiveStorage attachments, Slack and Teams sharing, `rake rbplot:perf`, CSP nonces, ActiveAdmin / Avo / Administrate / Blazer adapters |
| **Speed** | A million points in about 0.6 s in pure Ruby; the optional `rbplot-native` C extension (precompiled for Linux, macOS and Windows) is about five times faster with identical output. OpenSearch and DuckDB sources aggregate at pixel resolution in the database |
| **Elsewhere** | `@rbplot/wasm` (Node and browsers), a Python client (`packages/python`), the Arena benchmark against matplotlib and Vega-Lite (`benchmarks/arena`) |

## Development

```bash
bundle install
bundle exec rake test             # unit, golden-image, robustness and round-trip tests
bundle exec rake coverage         # line coverage for lib/ (CI requires 85%)
bundle exec rake golden:update    # re-record golden images after an intended visual change
BUNDLE_WITH=integrations bundle install   # optional: Numo, Polars, Rails and admin-panel tests
bundle exec rake test:native      # compile native/ and run everything against it
ruby script/build_map_packs.rb    # rebuild map data from Natural Earth
```

Recipes: [the cookbook](https://pranavgarg.in/rbplot/cookbook/) (100 charts, each with Ruby and JSON).
Guides: [dashboards](docs/guides/rails-dashboards.md), [moving from Chartkick](docs/guides/from-chartkick.md),
[emails](docs/guides/rails-emails.md), [PDF reports](docs/guides/pdf-reports.md),
[maps and networks](docs/guides/maps-and-networks.md), [admin panels](docs/guides/admin-panels.md),
[big data](docs/guides/big-data.md), [big data sources](docs/guides/big-data-sources.md).
Policies: [STABILITY.md](STABILITY.md), [SECURITY.md](SECURITY.md). Typed signatures:
[`sig/rbplot.rbs`](sig/rbplot.rbs).

See [ROADMAP.md](ROADMAP.md) for where the project is heading, and
[`llms.txt`](https://pranavgarg.in/rbplot/llms.txt) for a compact API reference aimed
at AI assistants.

## License

MIT. Built by [Pranav Garg](https://pranavgarg.in/).
