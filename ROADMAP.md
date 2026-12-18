# rbplot roadmap

**North star:** the shortest path from a question about data to a correct, good-looking,
shareable chart, whether the question comes from Ruby code, a Rails app or an AI agent.

The aim is to be the obvious choice where nothing dominant exists today: charts in **Rails
apps** (views, emails, PDFs, admin panels), **Ruby data work** (notebooks, Polars, DuckDB,
Numo), and **AI agents** (a chart format models write reliably and can check without
vision).

## Shipped in 0.5

| Theme | What landed |
|---|---|
| Correctness | Concise date labels; time zones (offsets, ActiveSupport, TimeWithZone data); locale-aware numbers with Indian lakh/crore grouping; SI, IEC and ISO-currency formatters; Helvetica AFM metrics for all text measurement; constrained layout across grid rows and columns; wrapping titles; layout-invariant tests (no overlaps, nothing off-canvas); backend text-parity tests |
| Defaults | `fig.polish!`; automatic fading of dense scatters plus critique advice; `Theme.from_brand` with colour-blind-safe ordering; `Rbplot.transition` animated SVG |
| Scale | `ax.datashade` for points and lines; M4 min/max envelopes; SQL `GROUP BY` pushdown for grammar charts on ActiveRecord; benchmark thresholds in CI with and without YJIT; `Raster.canvas_class` hook for a native rasterizer |
| Interactivity | Zoom that re-ticks in data space; linked zoom across charts; tooltip and link templates; sonification; CSP nonces |
| Rails | ViewComponent and Phlex components; `cache_key`; dark-mode email images via inline attachments; multi-page PDF reports; Prawn bridge; groupdate time zones |
| Data science | Robust LOESS with bootstrap bands, OLS diagnostics, residual plots, model curves for anything with `#predict`; world, India and US choropleths with three projections; network graphs; `Rbplot.show` |
| Agents | RFC 6902 JSON Patch on specs and in `rbplot_refine`; Vega-Lite import and export (validated against the official compiler in CI); honesty checks in `critique`; `rbplot from-python`; NL-to-chart benchmark harness |
| Trust | Generated RBS signatures checked in CI; deprecation helper and STABILITY.md; SECURITY.md with escaping tests; Rails guides; API reference generated from code |

## Shipped in 0.6

| Theme | What landed |
|---|---|
| Speed | `rbplot-native`, an optional C extension: datashade, dense scatters, LTTB and M4, KDE, network layouts and chart descriptions 2-20x faster, bit-for-bit identical output (CI runs every test against both) |
| Big interactive data | `fig.to_webgl_html`: WebGL2 points and lines with live, re-ticking axes, pan, wheel and box zoom, nearest-point tooltips through a grid index, Canvas 2D fallback; SVG series keep their z-order around the GPU layer |
| Admin panels | ActiveAdmin (Arbre `rbplot` component), Avo (`as: :rbplot_chart` field), Administrate (`Field::RbplotChart` with partials), Blazer (charts for saved queries); `Rbplot::Admin.chart` picks charts by Blazer's column rules and switches to WebGL for big results |
| Maps | 33 Natural Earth worldviews (`worldview: :ind`), India's official state boundaries with dissolved Ladakh and Jammu and Kashmir, an optional medium-detail pack with checksummed install (`rbplot maps install`), shapefile reading, named custom maps, reproducible `script/build_map_packs.rb` with topology-aware simplification |

## Still open

- **Publish to RubyGems.** The release workflow is ready. One-time step: add the repository as
  a trusted publisher on rubygems.org, then push a tag. `rbplot-native` publishes from `native/`.
- **Precompiled native gems** (rake-compiler-dock) for Linux, macOS and Windows, so
  `rbplot-native` installs without a compiler.
- **Public benchmark results** from `benchmarks/nl2chart` across models (needs API credits).
- **1.0 API freeze** once 0.6 has had real-world use (policy in STABILITY.md).
- **Community:** an examples repository, talks, a "chart of the week" series.

## Ideas, ranked

Ranked by how much they would move rbplot toward being the obvious choice for Ruby teams,
against the effort. Impact and effort are rough: S, M, L.

### Build next

1. **Live charts over Turbo Streams** (impact L, effort M). `fig.stream(channel)` plus
   `Rbplot::Live.append(channel, x:, y:)`: the WebGL widget already holds Float32 buffers, so
   appending a chunk is cheap. Ops dashboards, queue depth, sales on launch day, without a
   JavaScript build.
2. **Aggregation in the database for every big chart** (L, M). Datashade, histograms, box
   plots and percentiles as `GROUP BY floor(x / dx)` and `percentile_cont`, so a 50M-row table
   charts without loading rows. The grammar already pushes down `GROUP BY`; extend it.
3. **Fiscal calendars and Indian formats end to end** (M, S). `fiscal_year_start: 4` for
   April-March years, quarter labels like "Q1 FY26", lakh/crore on every axis and tooltip,
   Indian holidays on calendar heatmaps. Small effort, and nothing else does it well.
4. **Indic and other complex scripts** (L, M). Hindi, Tamil or Arabic labels need shaping.
   An optional HarfBuzz path (via a small FFI gem) for PNG and PDF, with SVG relying on the
   browser. Charts for Indian government and fintech reports need this.
5. **Precompiled `rbplot-native`, then Ractor-parallel reports** (M, M). Render a 200-page PDF
   on all cores.

### Rails and product

- `rails g rbplot:dashboard Order created_at total`: a filtered, cross-linked dashboard page
  with date-range controls, cached by `fig.cache_key`.
- `rbplot_chart cache: true`: Russian-doll caching keyed on the data, not the view.
- `fig.attach_to(record, :chart)`: ActiveStorage attachments for emails and PDFs, with alt
  text stored alongside.
- Share targets: `Rbplot::Share.slack(fig, channel:)` and Teams, uploading PNG with alt text.
- Scheduled KPI digests: a generator for ActiveJob plus mailer plus `Rbplot::Report`.
- Request-performance charts from `ActiveSupport::Notifications` (`rake rbplot:perf`).

### Data science

- Model plots: coefficient and forest plots, partial dependence, Kaplan-Meier survival
  curves with bands, Q-Q and Bland-Altman plots.
- Forecast bands (Holt-Winters or ETS in Ruby) and anomaly highlighting for time series.
- Units-aware axes with ruby-units or Unitwise: labels say "km/h" without being told.
- Polars and Daru extension methods: `df.rbplot.line(x: :date, y: :mrr)`.
- More geography: hexbin and dot-density maps, cartograms, district-level packs where the
  licence allows, map tiles in the HTML and WebGL widgets.

### Interaction and output

- Linked brushing in WebGL: select a region in one scatter, highlight those rows everywhere.
- Scrollytelling: a `story` mode with steps, annotations and transitions for data journalism.
- Tagged PDF and PDF/A (accessible, archivable), CMYK for print.
- Themes from design tokens: `Theme.from_tailwind("tailwind.config.js")` and Figma tokens.
- Colour-vision simulation and a contrast report: `fig.simulate(:deuteranopia)`.
- Constant-memory streaming SVG for very large vector output.

### Agents

- Chart from a screenshot: recover a spec from an image so old reports can be redrawn.
- Grounded questions over a chart: "which month peaked?" answered from the data, not pixels.
- `rbplot mcp --rails`: expose an app's named charts to agents as MCP resources.
- A GitHub Action that runs `rbplot audit` on chart specs and annotates pull requests.

### Reach

- `@rbplot/wasm` on npm: render Chart Spec JSON in the browser with the ruby.wasm bundle the
  playground already uses.
- A cookbook of a hundred recipes mirroring the matplotlib gallery, each with Ruby and JSON.
- Listings in the Avo, ActiveAdmin and Administrate ecosystems; a RubyConf talk.
- Fuzzing with ruzzy for the parsers (spec, GeoJSON, shapefile, Vega-Lite) and an SBOM.
