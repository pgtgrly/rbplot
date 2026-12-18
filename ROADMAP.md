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

## Shipped in 0.7

| Theme | What landed |
|---|---|
| Live and big | Live WebGL charts over Turbo Streams; histograms, box plots and datashading aggregated in SQL; precompiled `rbplot-native` gems; reports rendered in parallel |
| India and the world | Fiscal years ("Q1 FY26"), Indian holidays, Indic, Arabic and CJK text shaped with HarfBuzz and embedded in PDF; hexbin and dot-density maps, cartograms, map tiles |
| Archival output | Tagged PDF, PDF/A-2b and PDF/UA-1 (checked with veraPDF in CI), CMYK; colour-vision simulation and contrast reports; themes from design tokens and Tailwind; streaming SVG; scrollytelling stories; linked brushing |
| Data science | Coefficient, forest, partial dependence, Kaplan-Meier, Q-Q and Bland-Altman plots; Holt-Winters forecasts; anomaly highlighting; units-aware axes; data-frame accessors |
| Rails | Dashboard and digest generators, data-keyed view caching, ActiveStorage attachments, Slack and Teams sharing, request-performance charts |
| Agents | Questions answered from the data (`fig.ask`), specs embedded in images, chart-from-screenshot, app charts as MCP resources, `rbplot audit` as a GitHub Action |
| Reach | `@rbplot/wasm` for Node and the browser, a 100-recipe cookbook, fuzzing of every parser, a CycloneDX SBOM, a new site, talk and listing drafts in `community/` |

## Still open (needs the maintainer)

- **Publish.** RubyGems: add the repository as a trusted publisher, then push `v0.7.0` (and
  `native-v0.7.0` for the precompiled native gems). npm: create the `@rbplot` scope and the
  `NPM_TOKEN` secret, then push `wasm-v0.7.0`.
- **Public benchmark results** from `benchmarks/nl2chart` across models (needs API credits),
  and a live run of the chart-from-screenshot path.
- **District-level boundary packs.** India's districts need a source whose licence allows
  redistribution inside the gem; choosing one is a legal call, not a technical one.
- **Community.** Submit the drafts in `community/` (talk proposal, Avo, ActiveAdmin,
  Administrate and Ruby Toolbox listings) and start the chart-of-the-week series.
- **1.0 API freeze** once 0.7 has had real-world use (policy in STABILITY.md).

## Ideas, ranked

Impact and effort are rough: S, M, L.

1. **Native spreadsheet charts** (L, M). `fig.to_xlsx` writing real Excel chart objects, so
   finance teams get editable charts in the files they already send.
2. **Contiguous cartograms** (M, M). Gastner-Newman diffusion, so regions keep their
   neighbours while their areas follow the data.
3. **Tiles in static output** (M, S). An opt-in, cached tile fetcher so PNG and PDF maps can
   carry the same basemap the widgets show, with attribution.
4. **Bidirectional notebook widgets** (M, M). Brushing in IRuby sends the selected rows back
   to the kernel.
5. **A data table beside every PDF chart** (M, S). Tagged PDFs that carry the chart's data as
   a real table for screen readers, not only alt text.
6. **Spec diffs in plain words** (S, S). `Rbplot.explain_patch(before, after)` for agents and
   code review ("the y axis now starts at zero").
