# Changelog

All notable changes to `rbplot` are documented in this file.

## [0.6.0] - Unreleased

Builds the roadmap items 0.5 left open: a native accelerator, a WebGL renderer, admin-panel
adapters and official-boundary maps.

### Added
- **rbplot-native** (`native/`, optional gem): C versions of datashade binning, spreading and
  shading, the dense-scatter rasterizer, LTTB and M4 downsampling, KDE, the network force
  layout, `Data.finite_minmax` and the statistics behind chart descriptions. 2-20x faster
  with bit-for-bit identical output; `Rbplot.native?`, `RBPLOT_NATIVE=0`,
  `Rbplot::Native.disable { }`, `rake test:native`, `benchmarks/native.rb`.
- **WebGL widget:** `fig.to_webgl_html` and `fig.save(path, backend: :webgl)` draw point and
  line series with WebGL2 at full resolution (Canvas 2D fallback). Wheel, drag and box zoom
  with re-ticking x, y and grid; nearest-point tooltips; keyboard control; SVG series follow
  the zoom and keep their z-order. Rails helpers accept `interactive: :webgl`.
- **Admin panels:** `Rbplot::Admin.chart` / `.figure` for any SQL-shaped data with Blazer's
  chart rules plus maps; an Arbre `rbplot` component for ActiveAdmin, an Avo `rbplot_chart`
  field, `Administrate::Field::RbplotChart` with partials, and `Rbplot::Admin::Blazer` for
  saved queries. Large results switch to WebGL automatically.
- **Maps:** 33 national worldviews (`worldview: :ind`, `Rbplot.configure { |c| c.worldview }`),
  India's official boundaries, an optional medium-detail pack (`rbplot maps install medium`,
  SHA-256 checked, `detail: :medium`), ESRI shapefiles as `map:`, `Geo.register` for named
  maps, `rbplot maps list | install | geojson`, `script/build_map_packs.rb`.

### Changed
- Bundled boundaries are rebuilt from Natural Earth 10m with shared borders simplified once,
  so neighbouring regions stay flush. The India golden image changed accordingly.
- Chart descriptions compute their statistics in one pass (about 30% faster on large series)
  with unchanged results.
- The SVG marks y ticks, gridlines and the axes background with `rp-yaxis`, `rp-grid` and
  `rp-axes-bg` groups.

## [0.5.0] - Unreleased

Implements most of the roadmap (see ROADMAP.md for what remains).

### Added
- **Formatting:** locale-aware numbers (`Rbplot.configure { |c| c.locale = :de }`; `:en`, `:de`,
  `:fr`, `:es`, `:it`, `:pt`, `:ja`, `:in` with lakh/crore grouping), thousands separators from
  10,000, `:si`, `:bytes`, `:grouped` and ISO-currency formatters (`:inr`, `:eur`, `:gbp`, ...).
- **Dates:** concise labels that print only what changes, and time zones per axes or globally
  (offsets, ActiveSupport zones, and the zone of `TimeWithZone` data such as groupdate keys).
- **Layout:** Helvetica AFM font metrics for all text measurement; constrained layout aligns
  every grid row and column; long titles wrap; angled labels reserve their space.
- **Defaults:** `fig.polish!` (direct labels, no one-entry legends, honest bar axes, angled
  crowded labels, percent axes); dense scatters fade automatically; `Theme.from_brand(hex)`;
  `Rbplot.transition(a, b)` animated SVG.
- **Scale:** `ax.datashade` (points or lines, 1M points in ~1 s), `downsample: :minmax` (M4),
  SQL `GROUP BY` pushdown for grammar charts on ActiveRecord relations, benchmark thresholds in
  CI (with and without YJIT), `Raster.canvas_class` hook for a native rasterizer.
- **Interactivity:** zoom that re-ticks in data space, linked zoom (`link:`), `tooltip:` and
  `href:` per point, sonification (Listen / S), CSP nonces.
- **Rails:** `Rbplot::Report` multi-page PDFs, ViewComponent and Phlex components, mailer
  helpers with dark-mode `<picture>`, `fig.cache_key`, `fig.with_theme`, `Rbplot::Prawn.image`.
- **Data science:** `Rbplot::Stats` (robust LOESS, bootstrap bands, OLS with p-values),
  `ax.smooth`, `ax.residplot`, `ax.predict_curve`; maps (`ax.choropleth`, `ax.geo_scatter`) with
  bundled world / India / US boundaries and three projections; `ax.network`; `Rbplot.show`.
- **Agents:** RFC 6902 JSON Patch (`Rbplot.patch`, `rbplot_refine`), Vega-Lite import and export,
  honesty checks in `critique`, `rbplot from-python`, and an NL-to-chart benchmark harness.
- **Trust:** generated RBS signatures (`sig/rbplot.rbs`, checked in CI), `Rbplot.deprecate`,
  STABILITY.md, SECURITY.md, security tests, Rails guides in `docs/guides`.

### Fixed
- Bars on a log axis crashed the renderer.
- Script-embedded JSON now escapes `<`, `>` and `&` (defence in depth for interactive HTML and
  dashboards).
- CSS4, `tab:` and `C0`-`C9` colour names; `savefig(dpi:)`.

## [0.4.0] - 2026-12-18

### Removed
- The optional GR backend (`backend: :gr`). rbplot is now pure Ruby end to end; SVG, PDF, PNG,
  HTML and terminal output cover everything GR offered without a native install.

### Added
- **Lossless Chart Spec round trip.** Every plotting call is recorded and exported with the
  method's own parameter names; `Rbplot.from_spec(fig.to_spec)` rebuilds a pixel-identical
  figure for the object API, pyplot, grammar, facets, tidy data, twin and shared axes. Scales,
  legend, grid, layout spacing and sharing are exported too. `Grammar#to_spec`.
- **Dense scatter rasterization.** Above 4,000 points (or `rasterize: true`) markers are
  splatted into one anti-aliased image: SVG/HTML `<image>`, PDF image XObject with soft mask,
  PNG composited directly. 100k points: 11 MB -> 20 KB SVG, 8 s -> 1.3 s PNG.
- **Notebook display** via `to_iruby_mimebundle` on figures, grammar charts and dashboards.
- **Rails generator** `rails generate rbplot:install` (initializer + Stimulus brush controller)
  and `Rbplot::Rails.default_theme`.
- **Numo::NArray** matrices for heatmap, contour, quiver, streamplot, surface and confusion
  matrix; specs export Numo arrays, Polars frames and ActiveRecord results.
- **Tests:** golden-image visual regression (`rake golden:update`), a robustness sweep over 24
  plot types x 12 awkward inputs x 5 backends, spec round-trip tests, stdlib line coverage
  (`rake coverage`, 85% floor in CI), a no-locale CI run, and an optional integrations job
  (numo-narray, polars-df, railties).
- Release workflow publishing to RubyGems on `v*` tags (trusted publishing).

### Changed
- **Ticks** use the extended Wilkinson algorithm: 1/2/2.5/5 x 10^n steps, inside the limits,
  zero included when spanned. Previously some axes got only one to three ticks. Date axes tick
  on midnights, Mondays, and month and year starts.
- Panels with shared axes align their plot areas, so gridlines line up even when one panel
  has a legend.
- The CLI parses CSV with one built-in RFC 4180 parser on every Ruby version.

### Fixed
- MCP server crashed on non-ASCII chart text when launched without a UTF-8 locale.
- `ax.pie(values)` without labels crashed on render.
- NaN values crashed bar, barh, errorbar, waterfall and funnel charts; Infinity crashed
  treemaps and funnels.
- Values near `Float::MAX` overflowed ticks, padding, statistics, the PNG rasterizer and the
  terminal backend; ranges below 1e-15 were treated as constant.
- `ax.scatter(rows, x:, y:, hue:)` without `size:` raised "Column :default missing".

## [0.3.0] - 2026-12-18

### Added — 2026 Research-Backed SOTA, Interactive Analytics & Official MCP Apps
- **Channel-Based Grammar of Graphics (`Rbplot.grammar` & Chart Spec v1 Grammar Mode)**:
  - Explicit channel API (`Rbplot.grammar(data).mark(:bar).encode(x:, y:, color:, size:, label:, facet:, sort: :calendar, aggregate: :sum, yformatter: :currency)`) and declarative `Rbplot.from_spec({ data:, mark:, encode: })` directly solving LLM encoding-mismatch errors (`arXiv:2610.01873`).
  - Automatic **Natural / Calendar Category Sorting** (`Rbplot::Data.natural_sort_categories`) ordering weekdays (`Mon..Sun`), months (`Jan..Dec`), quarters (`Q1 2025..Q4 2026`), priorities, sizes, and numeric prefixes semantically instead of alphabetically.
  - **Strict Unknown-Key Rejection** with Levenshtein `Did you mean...?` diagnostics + **`fig.resolved_spec`** materializing all computed defaults (`xlim`, `ylim`, theme, scales, formatters).
  - **Calibrated No-Revision Gate (`arXiv:2611.38442`)**: `Report#should_revise?` & `Report#revision_scope` (`:none | :minor_style | :structural`) stop `auto_fix!` from degrading already-clean A+ charts unless `force: true`.
- **Pure-Ruby `ggrepel` 2D Force-Directed Label Placement (`Rbplot::Layout::Repel`)**:
  - `ax.scatter(..., point_labels:, repel: true)` and auto-placed annotations run a deterministic 2D physics solver (golden-angle init, AABB repulsion, marker-obstacle repulsion, spring attraction, strict plot-box clamping, and crisp hairline leader lines) achieving 0 label overlaps on dense clusters.
- **Chartability / CMU Data Navigator Accessibility (`HtmlBackend` v3)**:
  - `fig.to_interactive_html` now includes `tabindex="0"`, `ArrowLeft`/`ArrowRight` point stepping, `ArrowUp`/`ArrowDown` series switching, `Home`/`End` jumps, `aria-live="polite"` readouts, `T` toggle for a full semantic HTML `<table>`, adaptive dark/light toolbar buttons, and mobile reflow.
- **Mosaic-Style Client-Side Cross-Filtering Dashboards (`Rbplot::Dashboard` & `rbplot_dashboard`)**:
  - Zero-CDN interactive dashboards compiling from Ruby/Rails (`filter`, `kpi`, `bar`, `line`, `scatter`, `table`) with instantaneous `< 2ms` linked cross-filtering and `rbplot:filter` DOM events.
- **Ecosystem & Official MCP Apps (SEP-1865 + MCP 2026-07-28)**:
  - Official **MCP Apps Extension (`io.modelcontextprotocol/ui`, `2026-01-26`)**: serves interactive `ui://rbplot/viewer` (`mimeType: "text/html;profile=mcp-app"`), attaches `_meta.ui.resourceUri` to visual tools, and returns `structuredContent` with live SVG + `resolved_spec` for Claude, ChatGPT, VS Code Copilot, Cursor, and Goose.
  - **MCP `2026-07-28` `server/discover`** stateless capability discovery endpoint.
  - **`Rbplot.ruby_llm_tools`** (`Rbplot::Integrations::RubyLLM`) native zero-coupling tool bridge for `ruby_llm` v2.0.
  - Zero-coupling **DuckDB::Result** & **ActiveRecord::Result** direct duck-typing in `Rbplot::Data`.
- **Editorial Docs Site + Full SEO & AEO**:
  - Redesigned `https://pranavgarg.in/rbplot/` with toggleable Obsidian/Alabaster editorial styling, live interactive Hero telemetry, live Cross-Filtering Dashboard, live Chart Spec v1 + `ruby.wasm` Playground, 1200×630 native `og-image.png`, JSON-LD `@graph` (`SoftwareSourceCode`, `FAQPage`, `HowTo`), `robots.txt` for search & AI crawlers, `sitemap.xml`, `llms.txt`, `llms-full.txt`, and published `schemas/spec.v1.json`.

## [0.2.0] - 2026-12-18

### Added — Beyond Matplotlib & Agentic v2
- **8 New Better-Than-Matplotlib Plot Types + Small Multiples**:
  - `Rbplot.facet` / `Rbplot::FacetGrid` (Seaborn-grade small multiples with `col:`, `row:`, `col_wrap:`, shared axes).
  - `ax.sankey` (multi-column topological flow diagram with cubic-Bézier ribbons).
  - `ax.treemap` (Bruls-Huizing-van Wijk squarified treemap with auto WCAG tile labels).
  - `ax.cohort_heatmap` (SaaS retention cohort triangle with sample-size column and `%` cells).
  - `ax.bullet` (Stephen Few executive bullet chart with qualitative range bands and target tick).
  - `ax.fan_chart` (multi-quantile observability/forecasting percentile bands `p10–p90`, `p25–p75`, `p50`, `p99`).
  - `ax.confusion_matrix` (ML confusion matrix with row-normalization and accuracy header), `ax.roc_curve` (trapezoidal AUC + shaded fill), and `ax.pr_curve` (Average Precision).
- **Plotly-Grade Zero-CDN Interactive HTML (`HtmlBackend` v2)**:
  - True nearest-point snapping tooltips with floating swatch/label card and target halo ring.
  - Click-drag zoom & horizontal brush selection emitting native `rbplot:brush` DOM events for Rails/Stimulus/Turbo dashboards + double-click reset.
  - One-click client-side CSV & SVG export.
- **Stateful Agentic Loop & Auto-Storytelling**:
  - `fig.patch(ops)` (`Rbplot::Agent::Patch`) with `highlight_series` editorial spotlighting, `set_theme`, `add_hline`, `add_annotation`, `annotate_insights`, etc.
  - `fig.annotate_insights!` deterministic CUSUM step-change changepoint, `|z|` anomaly, and peak callout placement.
  - Stateful MCP server (`rbplot mcp`) with per-session `figure_id` registry and 2 new tools (`rbplot_refine`, `rbplot_diff` — 8 tools total).
  - Expanded 15-check `fig.critique` adding pie micro-sliver and dual-axis ambiguity audits.
  - Lossless `#to_spec` round-trip serialization across modern & SaaS artists.
- **Typography, HiDPI & Adaptive Dark/Light Mode**:
  - `:adaptive` SVG theme emitting CSS custom properties switching automatically on `@media (prefers-color-scheme: dark)` and `.dark`.
  - 2× Retina HiDPI pure-Ruby PNG export (`fig.to_png(scale: 2)`), plus international currency & Greek/math glyphs (`€`, `£`, `₹`, `¥`, `α`, `β`, `Δ`, `μ`, `π`, `σ`, `Σ`, `Φ`, `Ω`, `≤`, `≥`, `≠`, `≈`, `∞`, `√`, `÷`) in `VectorFont`.
- **Rails v2**: Added 10 new helpers (`rbplot_sankey_chart`, `rbplot_treemap_chart`, `rbplot_cohort_heatmap`, `rbplot_bullet_chart`, `rbplot_fan_chart`, `rbplot_roc_curve`, `rbplot_confusion_matrix`, `rbplot_facet_chart`, `rbplot_auto_chart`, `rbplot_stream_chart`) and 2× Retina default + auto alt-text on `rbplot_email_image_tag`.

## [0.1.0] - 2026-12-18
- Initial zero-dependency pure-Ruby release with 35+ Matplotlib-grade plot types, 6 backends, WCAG AA themes, Chart Spec v1 + JSON Schema, zero-vision-token visual critique & auto-fix, statistical readback, auto-charting, snapshot diffing, Rails Railtie, CLI, and MCP server.
