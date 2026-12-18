# rbplot roadmap

**North star:** the shortest path from a question about data to a correct, good-looking,
shareable chart, whether the question comes from Ruby code, a Rails app or an AI agent.

The goal is not more chart types than Matplotlib. It is to be the obvious choice in three
places where nothing dominant exists today:

1. **Rails apps:** charts in views, emails, PDFs and admin panels, with no JavaScript build.
2. **Ruby data work:** notebooks, Polars, DuckDB, Numo and scripts.
3. **AI agents:** a chart format that models write reliably and can check without vision.

Everything below serves one of those. Items are grouped by theme, then sequenced at the end.

---

## 1. Correctness people can trust

Most people judge a plotting library on the boring details, and this is where Matplotlib's
20 years show.

- **Concise date labels.** Label only what changes: `Jan 6, 13, 20, 27, Feb 3`, with the
  year shown once (like Matplotlib's ConciseDateFormatter). Add time zone awareness through
  `ActiveSupport::TimeZone`, and handle DST boundaries.
- **Number formatting that reads like a person wrote it.** Thousands separators (`57,500`,
  not `57500`), locale-aware grouping (`57.500` in German), Indian lakh and crore grouping
  (`₹12,34,567`), SI and IEC prefixes, and currency by ISO code.
- **Real font metrics.** Ship AFM metrics for the PDF base fonts and an open-licensed UI
  font, so text widths, label-collision checks and layout are exact rather than estimated.
  Subset-embed that font in PDF and PNG so every backend looks the same.
- **Constrained layout.** A single solver that aligns every panel, colorbar, suptitle and
  legend. Plot areas of shared axes already align; extend that to every grid row and column.
- **Layout invariants as tests.** Use the scene graph to assert that no text overlaps, no
  text leaves the canvas, and every tick label is readable, for every golden chart and for
  randomized inputs.
- **Backend parity tests.** SVG, PDF and PNG of one figure should produce the same scene
  graph. Test it.

## 2. Beautiful by default

The defaults are the product. Most charts are never styled.

- **Automatic polish pass.** Label lines directly when there are five or fewer series, drop
  redundant legends, put units in the title ("Revenue, $K") instead of on every tick, and
  start bar axes at zero.
- **Overplotting awareness.** Dense scatters saturate into a blob today. Detect it and lower
  the alpha, or switch to hexbin or density shading, and say so in `fig.critique`.
- **Brand themes from one colour.** `Rbplot::Theme.from_brand("#c2410c")` derives a full
  OKLCH palette, light and dark variants and accessible text colours, and checks them for
  colour-vision deficiency.
- **Animated transitions** between two figure states (computed as a spec diff), for
  dashboards and for storytelling.

## 3. Performance and scale

- **Aggregation for millions of points.** Bin to a pixel grid, then shade, as Datashader
  does. Scatter layers are already rasterized; this generalizes it to lines, heatmaps and
  time series with min/max envelopes.
- **Push aggregation down to the database.** `Rbplot.grammar(Order.all).encode(x: :day,
  y: :total, aggregate: :sum)` should run `GROUP BY` in SQL (ActiveRecord, DuckDB) instead
  of loading rows. Charting a billion-row table should cost one query.
- **Optional native accelerator.** A separate `rbplot-native` gem (Rust or C) for
  rasterization and KDE. The core stays pure Ruby, and the fast path is picked up when
  installed, the way `rsvg-convert` already is.
- **Benchmarks in CI** with regression thresholds and YJIT-tuned hot paths.

## 4. Interactivity

- **Zoom that re-ticks.** Interactive HTML currently zooms by rescaling the SVG viewBox,
  which enlarges text and markers and leaves tick values stale. Ship the spec plus a small
  client renderer, so zoom and pan recompute ticks, labels and marker sizes properly.
- **Canvas or WebGL for huge interactive charts** (1M+ points), driven by the same spec.
- **Linked brushing across any figures on a page**, not only inside `Rbplot.dashboard`, using
  a tiny shared event bus.
- **Tooltip templates and drill-down links** (`href: ->(row) { order_path(row) }`), which
  work naturally with Turbo.
- **Accessibility beyond tables.** Sonification (hear the line), richer `aria` descriptions
  generated from `fig.describe`, and full keyboard support in dashboards.

## 5. The Rails story

- **Components:** `Rbplot::ChartComponent` for ViewComponent, a Phlex component, and Turbo
  morph-friendly stable IDs.
- **Caching:** output is deterministic, so a fragment cache key can be a digest of the spec.
  Add `fig.cache_key` and document the pattern.
- **Email:** dark-mode-aware PNGs (`prefers-color-scheme` in email CSS), Outlook-safe
  markup, and retina sizing tuned per client.
- **PDF reports:** multi-page documents mixing figures, tables and text, or a Prawn
  integration that embeds vector charts.
- **Admin and BI tools:** adapters for Blazer, Avo, ActiveAdmin and Administrate.
- **groupdate integration:** `Order.group_by_week(:created_at).sum(:total)` should go
  straight into a chart with correct date ticks and gap handling.

## 6. Data science in Ruby

- **Statistics layer:** LOESS and spline smoothers, bootstrap confidence intervals,
  regression diagnostics, and an optional bridge to Rumale models.
- **Maps:** choropleths and point maps with bundled, simplified world, country and
  Indian-state boundaries and common projections. This is the biggest gap against Plotly.
- **Network graphs:** force-directed layouts that reuse the label-repulsion solver.
- **Notebook polish:** `Rbplot.show` for automatic display, and widgets that keep state in
  Jupyter.

## 7. Built for AI agents

The lossless spec makes several things possible that weren't before.

- **Edits as patches.** Agents change charts with JSON Patch on the spec (`rbplot_refine`
  accepting RFC 6902), which is cheaper and safer than regenerating code.
- **Vega-Lite import and export.** Models already write Vega-Lite well. Accepting it as
  input (and exporting to it) gives agents a familiar on-ramp and interoperability with
  that ecosystem.
- **Misleading-chart checks** in `fig.critique`: truncated bar axes, dual axes that imply
  correlation, area or volume distortion, cherry-picked ranges and missing baselines.
- **A public benchmark.** Natural-language-to-chart tasks (nvBench-style), scored with
  rbplot specs against Vega-Lite and Matplotlib code, with published results.
- **Translate from Python.** `rbplot from-python script.py` converts common pyplot code.

## 8. Trust and adoption

- **Publish to RubyGems.** The release workflow is ready; it needs the trusted publisher set
  up once.
- **Reference docs generated from code.** One page per plot type, built from method
  signatures, spec field names and the golden-image gallery, so docs cannot drift.
- **RBS type signatures** for IDE completion and for agents that read types.
- **A 1.0 API freeze** with semantic versioning and a deprecation policy.
- **A strict Content Security Policy option** for interactive HTML (no inline scripts, nonce
  support), plus documented XSS guarantees for SVG output.
- **Community:** a Rails guide per use case (dashboards, emails, PDF reports), an examples
  repository, and conference talks.

---

## Sequencing

| Release | Focus |
|---|---|
| **0.5** | Concise dates, thousands separators, font metrics; zoom that re-ticks; Vega-Lite import; RBS signatures; first RubyGems release |
| **0.6** | SQL aggregation pushdown; Datashader-style aggregation; maps; ViewComponent/Phlex; Prawn PDF reports |
| **0.7** | Constrained layout; misleading-chart checks; JSON Patch refine; brand themes |
| **1.0** | API freeze, generated reference docs, public agent benchmark |

## Ideas worth trying later

- Chart from a screenshot: recover a spec from an image of a chart, so old reports can be
  re-rendered.
- Live charts over Turbo Streams or ActionCable that append points without re-rendering.
- A `ruby.wasm` playground where the spec editor, the Ruby code and the chart stay in sync
  both ways.
