# Changelog

All notable changes to `rbplot` are documented in this file.

## [1.0.0] - Unreleased

The first stable release. The core API is frozen until 2.0; see [STABILITY.md](STABILITY.md)
for what is stable and what is still experimental. 0.7.0 was never published on its own;
its changes (below) ship in 1.0.0.

### Fixed (from an outside review and from new property tests)

- The MCP server stopped at the first line that wasn't JSON. It now replies with a
  JSON-RPC -32700 parse error and keeps going, answers batches, rejects non-object messages
  with -32600, and echoes a client's protocol version only if it supports it.
- `to_png` used `rsvg-convert` whenever it was installed, so the same chart could differ by
  machine. PNG is now pure Ruby unless you pass `native: true`.
- `to_pdf` raised `Encoding::CompatibilityError` for accented text such as "São Paulo".
- Degree, plus-minus, micro and similar signs printed as "?" in PDFs that use the standard
  fonts.
- Values around 1e-27 drew zero-height bars, tick labels for values of 1e15 and up printed
  every digit, and data below 1e-12 showed "0" on every tick.
- Histograms (in memory, SQL, OpenSearch, DuckDB) could drop the maximum value to rounding.
- LTTB downsampling could drop a series' global minimum or maximum (it did in 18 of 50
  noisy test series); it now always keeps both.
- A `nil` bar value was drawn as a zero-height bar; it is now missing, and counted as such.
- SVG ids were random, so the same chart never rendered to the same bytes; they now come
  from the chart's content.
- The scene graph marked every element as part of the legend; facet grids used
  matplotlib-sized gaps and misaligned rows; Vega-Lite import and export dropped
  `scale.domain`; horizontal bar charts drew a zero line through the first bar.
- Polygon fills rescanned every edge on every row: a 100,000-point area now fills in 3.3 s
  instead of 11.8 s, and maps draw faster.
- Wording: no "SOTA", "zero-hallucination", "-grade" or unverifiable paper citations in
  the gemspec, comments, CLI or tool descriptions.

### Added

- **Chartkick-compatible helpers**: `line_chart`, `pie_chart`, `column_chart`, `bar_chart`,
  `area_chart`, `scatter_chart`, `geo_chart` and `timeline` take Chartkick's data shapes and
  options and render server-side SVG with no JavaScript. Opt in with
  `config.rbplot.chartkick = true`. URL data sources load through a signed `<turbo-frame>`;
  mailer views get inline PNGs. Guide: moving from Chartkick.
- **A million points in under a second** in pure Ruby: scatters above 50,000 points become
  a density image, lines above 100,000 points keep a min/max envelope at pixel resolution;
  alt text and the linter say so. `rbplot-native` is about five times faster again.
  `benchmarks/million.rb` runs in CI, with matplotlib and Plotly comparisons.
- **Linter** (`Rbplot::Critic.analyze`, `fig.lint`) for rbplot figures, Chart Specs and
  Vega-Lite specs: perceptual, accessibility, layout, data-integrity, time-axis,
  statistical, units and privacy checks, suggested fixes, and a corrected spec.
  `fig.redact!` masks emails, phone, card and ID numbers.
- **Verification manifest** (`fig.verify`, `to_svg(manifest: true)`): data accounting,
  scale monotonicity, bar lengths from zero, stack totals, extrema kept when downsampling,
  geometry inside the canvas; each marked exhaustive or heuristic. `fig.receipt!` prints a
  footer with values drawn, missing, a data fingerprint and checks passed.
- **Chart history**: `commit`, `log`, `undo`, `redo`, `checkout`, `spec_diff`, `replay`,
  and the `.rbplot` file (spec, JSON Patch history, fingerprint, verification; optionally
  without data).
- **Recommendations**: `Rbplot.recommend(rows, intent: ...)` ranks charts with reasons and
  rejections, without a model call; `Rbplot.explore` draws the top candidates.
- **New chart forms**: `vintage`, `delta` (and `Rbplot.diff_chart`), `rank_probabilities`,
  `evidence_bar`, `driver_bridge`, `lens_bar`, `agent_trace`, `Rbplot.sentence`.
- **24 design styles** (`:brutalist`, `:punk`, `:boho`, `:swiss`, `:bauhaus`, `:memphis`,
  `:art_deco`, `:synthwave`, `:terminal`, `:risograph`, `:wabi_sabi`, `:kawaii`, `:sketch`
  and more) with outlines, offset shadows, hatching, glow, hand-drawn wobble, textures and
  frames in every backend, each checked for contrast and colour-blind separation; PNG and
  PDF use the style's typeface when it is installed.
- **Agent tools**: `rbplot_profile_data`, `rbplot_recommend_chart`, `rbplot_inspect_scene`,
  `rbplot_verify`, `rbplot_lint`, `rbplot_compare`, `rbplot_history` (18 tools in all);
  `server.json` for the MCP registry.
- **Big data sources**: `Rbplot::Sources::OpenSearch` and `Rbplot::Sources::DuckDB` push
  pixel-sized aggregations to the database; `ax.plot_source`, lazy `ax.datashade` sources.
- **Responsive charts**: `fig.to_responsive_html` and `rbplot_chart(responsive: true)`
  switch to a phone layout with a CSS container query.
- `to_png(transparent: true)`; Thai text through FreeSerif when no Noto Thai is installed.
- **The Arena** (`benchmarks/arena`): rbplot, matplotlib and Vega-Lite drawing the same 18
  tasks with their defaults, objective scores, blind-vote pairs, an optional blind judge,
  and a monthly workflow. NL-to-chart leaderboard.
- **Python client** (`packages/python`): `render`, `lint`, `verify`, `recommend`, a
  persistent MCP session and `from_pandas`.
- Property, metamorphic and cross-backend tests (`test/test_properties.rb`).
- Site: design styles, features, the Arena with blind voting, search, recipes you can edit
  and run in the page and copy as a Rails view, international examples; the home page went
  from 802 KB to 111 KB.

### Changed

- Maps moved to the `rbplot-maps` gem and admin-panel adapters to `rbplot-admin`, released
  in lockstep and loaded automatically when installed; without them, those calls raise
  `Rbplot::MissingExtensionError` naming the gem. The core gem is 31% smaller.
- The default palette's order keeps the first four colours apart for colour-blind readers;
  the critique now checks stacked, grouped and pie colours too.
- Box-plot medians use the theme's ink colour; categorical horizontal bars list the first
  category at the top; the interactive toolbar moves above long titles.

## [0.7.0] - Not released separately (included in 1.0.0)

Everything 0.6's roadmap left open: live charts, SQL pushdown, fiscal calendars, complex
scripts, archival and accessible PDF, model plots, more geography, agent features, Rails
product features, precompiled native gems, a browser package, a cookbook, fuzzing and a new
site.

### Security
- `Rbplot.from_spec` no longer reads local files named as a choropleth `map:`; a spec from a
  model or an MCP client could read any file and see it echoed in the parse error. Maps in
  specs must be bundled, registered with `Rbplot::Geo.register`, or inline GeoJSON
  (`allow_files: true` restores the old behaviour for trusted specs). GeoJSON parse errors
  never include the input. MCP tool `output_path` must stay inside the working directory
  (or `RBPLOT_MCP_OUTPUT_DIR`).
- Parsers hardened against hostile input (found by fuzzing): malformed specs, Vega-Lite,
  GeoJSON, shapefiles, dBASE files and fonts raise rbplot errors instead of crashing; specs
  bound counts and layout numbers (a `horizon: 1e308` forecast no longer hangs); the font
  parser caps character maps and composite-glyph work (a crafted font took 8.5 s a glyph).

### Added
- **Live charts:** `fig.to_webgl_html(live:)`, the `rbplot_live_chart` Rails helper and
  `Rbplot::Live.broadcast` append points to the WebGL buffers over Turbo Streams, with a
  follow mode that slides the window.
- **SQL pushdown:** `ax.hist(relation, column:)`, `ax.boxplot(relation, column:, by:)` and
  `ax.datashade(relation, x:, y:)` aggregate in the database (`percentile_cont` on
  PostgreSQL, portable SQL elsewhere).
- **Fiscal calendars and Indian formats:** `fiscal_year_start` / `fiscal_year_label` (axis or
  config) give "Q1 FY26" ticks; `calendar_heatmap(holidays: :india)`; locale-aware tick
  labels in the widgets.
- **Complex scripts:** a pure-Ruby TrueType reader, HarfBuzz shaping through Fiddle when
  libharfbuzz is installed, font fallback across registered and system fonts
  (`Rbplot.register_font`), glyph outlines in PNG, embedded Type0 fonts with ToUnicode in PDF,
  shaped text measurement for layout.
- **PDF:** `to_pdf(tagged:, pdfa:, pdfua:, color: :cmyk, icc_profile:, embed_fonts:, lang:, alt:)`
  and the same options on `Rbplot.report`: a structure tree (Figure with alt text, headings,
  paragraphs, tables), PDF/A-2b and PDF/UA-1 (validated with veraPDF in CI), DeviceCMYK.
  `--pdfa`, `--pdfua`, `--tagged`, `--cmyk` and `--font` on the CLI.
- **Model plots:** `coefplot`, `forestplot` (inverse-variance pooling), `partial_dependence`,
  `kaplan_meier` (Greenwood bands), `qqplot`, `bland_altman`, `forecast` (Holt-Winters),
  `anomalies` (detrended robust scores).
- **Units and data frames:** ruby-units and Unitwise quantities label and convert axes;
  `df.rbplot.line(x:, y:)` on Polars, Daru and Rover frames.
- **Geography:** `geo_hexbin`, `dot_density`, `cartogram(kind: :dorling | :noncontiguous)`,
  and `tiles(:osm | :carto_light | :carto_dark | url)` with re-tiling in the WebGL widget.
- **Agents:** `fig.ask(question)` answers from the data; specs embedded in SVG and PNG
  (`embed_spec: true`) and `Rbplot.from_image`; chart-from-screenshot through Claude
  (`Rbplot::Agent::Vision`, optional `anthropic` gem); `Rbplot.register_chart` with MCP
  resources and `rbplot mcp --rails`; `rbplot audit` with GitHub annotations and a composite
  GitHub Action.
- **Rails:** `rails g rbplot:dashboard` and `rails g rbplot:digest`; `rbplot_chart(cache:)`;
  `fig.attach_to(record, :chart)` for ActiveStorage; `Rbplot::Share.slack` and `.teams`;
  request-performance charts (`rake rbplot:perf`); `Rbplot.report(parallel:)` renders figures
  in forked workers.
- **Output:** `fig.simulate(:deuteranopia | ...)`, `fig.contrast_report`,
  `Theme.from_tokens` / `from_css` / `from_tailwind`, `fig.stream_svg(io)`, `Rbplot.story`
  scrollytelling, WebGL linked brushing across charts.
- **Packaging:** precompiled `rbplot-native` gems for Linux, macOS and Windows (workflow
  `native-gems.yml`); `@rbplot/wasm` on npm renders Chart Spec JSON in Node and the browser
  (workflow `npm.yml`); a CycloneDX SBOM on each release.
- **Cookbook:** 100 recipes (`examples/cookbook/recipes.rb`), each tested for rendering,
  critique and spec round trips.
- **Fuzzing:** `fuzz/` targets for every parser, a pure-Ruby mutation fuzzer in CI and ruzzy
  harnesses for coverage-guided runs.

### Changed
- Chart Spec v1 keeps explicit ticks, aspect, fiscal settings, inset axes and figure-level
  titles; accepts colour lists; validates text fields, `where:` and nested axes.
- Bars accept dates and sit on a date axis. Dense y-tick labels are thinned. Heatmap
  annotations show whole numbers without decimals (`fmt: :auto`). Bullet metrics accept
  `value:`. `Theme.from_tokens` accepts plain hashes.
- The documentation site was rebuilt from scratch.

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
