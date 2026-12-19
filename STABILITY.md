# Stability and deprecation policy

rbplot follows [Semantic Versioning](https://semver.org/). From 1.0, the public API below
changes incompatibly only in a major release (2.0). Minor releases add features and may
deprecate; patch releases fix bugs. Every change is listed in the CHANGELOG.

## Support

- The latest minor release gets bug fixes and security fixes. Security fixes are also
  backported to the previous minor release for six months after a new one ships.
- Report security problems privately as described in [SECURITY.md](SECURITY.md).

## What counts as public API

- Everything declared in [`sig/rbplot.rbs`](sig/rbplot.rbs) and, for maps,
  [`gems/rbplot-maps/sig/rbplot-maps.rbs`](gems/rbplot-maps/sig/rbplot-maps.rbs). Both are
  generated from the code (`ruby script/generate_rbs.rb`) and CI fails if they are stale,
  so the documented surface and the real one cannot drift.
- Chart Spec v1 (`rbplot.spec.v1`): keys accepted by `Rbplot.validate_spec`, and the
  rule that a series is a plotting call whose keys are the Ruby method's parameter
  names. New optional keys may be added in minor releases; existing keys keep their
  meaning for the life of v1.
- The CLI commands listed by `rbplot help`, and the MCP tool names and argument
  names.

### Stable from 1.0

The core is frozen until 2.0: `Figure` and `Axes` plotting methods and their options,
the SVG, PNG, PDF and HTML outputs, `to_pdf` archival and accessibility options, Chart Spec
v1, `Rbplot.from_spec` and `validate_spec` (including `allow_files:`), the CLI, the MCP
tool names and arguments, the Rails helpers (`rbplot_chart` and friends) and the
Chartkick-compatible helpers, `Rbplot::Critic` / `fig.lint` and `fig.verify` (new
diagnostic codes and new verification properties may be added in minor releases; existing
ones keep their meaning), chart history and the `.rbplot` file format (`rbplot/1`), and
`Rbplot::MissingExtensionError`.

### Experimental

These work and are tested, but their API may change in a minor release without a
deprecation cycle. Each change is still listed in the CHANGELOG.

- The WebGL widget's browser-side API (`element.rbplot`), live charts over Turbo Streams
  (payload and stream action), sonification, story mode, and animation.
- 3D plots (`plot3d`, `plot_surface`, `plot_wireframe`, `scatter3d`).
- Vega-Lite import and export, `rbplot from-python`, and `Rbplot.from_image` (vision).
- `Rbplot::Sources` (OpenSearch, DuckDB), SQL pushdown options, and density-image options
  (`aggregate:` thresholds and colouring).
- The new chart forms (`vintage`, `delta`, `rank_probabilities`, `evidence_bar`,
  `driver_bridge`, `lens_bar`, `agent_trace`, `Rbplot.sentence`), `Rbplot.recommend` and
  `Rbplot.explore` scores, and `to_responsive_html`.
- The look of the design styles (names are stable; their palettes and effects may be
  refined), and `Theme` effect keys.
- `fig.ask` answer fields, `Rbplot::Share`, the generated dashboard and digest templates.
- The `rbplot-admin` adapters' option names and the map pack file format.
- The `@rbplot/wasm` JavaScript API, the Python client, and the Arena and benchmark
  tooling.

### Behaviour changes in 1.0

- `Rbplot.from_spec` does not read local files named as a choropleth `map:` (since 0.7, a
  security fix). Register such files with `Rbplot::Geo.register`, or pass
  `allow_files: true` for specs you wrote yourself.
- `to_png` renders in pure Ruby unless you pass `native: true`; it used to use
  `rsvg-convert` whenever it was installed.
- A `nil` bar value is drawn as missing (and counted as missing) rather than as zero.
- Categorical horizontal bars list the first category at the top.

Not public: anything under `Rbplot::Backends`, `Rbplot::Artist`, `Rbplot::Agent`
internals not listed in the signatures, private methods, and the exact pixels of
the default themes (visual defaults improve between releases; golden-image tests
pin them per release).

## Deprecations

1. A deprecated method or option keeps working until the next major release.
2. It warns once per process on stderr through `Rbplot.deprecate`, naming the
   replacement. (These warnings show even when Ruby's own `:deprecated` category is
   off, since that category is hidden by default.)
3. The CHANGELOG lists it under **Deprecated** with the planned removal version.

Control the warnings with `RBPLOT_DEPRECATIONS`:

| Value | Effect |
|---|---|
| unset / `warn` | warn once per message |
| `0` / `false` | silent |
| `raise` | raise `Rbplot::Deprecation::Error` (use in CI before upgrading) |

## Supported Ruby versions

Ruby 3.1 and newer. A Ruby version is dropped only in a minor release, and only after
it reaches end of life upstream.
