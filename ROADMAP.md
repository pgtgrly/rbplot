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

## Still open

These need something this repository can't provide on its own, or are larger bets.

- **Publish to RubyGems.** The release workflow is ready. One-time step: add the repository as
  a trusted publisher on rubygems.org, then push a `v0.5.0` tag.
- **Public benchmark results.** The harness (`benchmarks/nl2chart`) is in place and its
  reference answers score 100%. Running real models costs API credits; publish rbplot-spec
  vs Vega-Lite results per model once it has been run.
- **Native accelerator gem.** The hook exists (`Rbplot::Raster.canvas_class`); a separate
  `rbplot-native` gem (Rust or C) for rasterization and KDE is not written yet.
- **Canvas or WebGL client renderer** for interactive charts with 1M+ points. Static output
  already scales through datashading.
- **Admin and BI adapters:** Blazer, Avo, ActiveAdmin, Administrate.
- **Official-boundary map packs** (for example India's official political map) as optional
  GeoJSON downloads; bundled data follows Natural Earth's default worldview.
- **1.0 API freeze.** The policy is written (STABILITY.md); freezing is a release decision
  once 0.5 has had real-world use.
- **Community:** an examples repository, conference talks, a "chart of the week" series.

## Ideas worth trying later

- Chart from a screenshot: recover a spec from an image so old reports can be re-rendered.
- Live charts over Turbo Streams or ActionCable that append points without re-rendering.
- A `ruby.wasm` playground where the spec editor, the Ruby code and the chart stay in sync
  both ways.
