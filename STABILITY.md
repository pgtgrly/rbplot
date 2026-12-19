# Stability and deprecation policy

rbplot follows [Semantic Versioning](https://semver.org/). Before 1.0, minor
releases (0.x) may change behaviour, but every change is listed in the CHANGELOG
and removals go through a deprecation first.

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

New in 0.6 and still settling (may change in a minor release without a deprecation
cycle): the WebGL widget's browser-side API (`element.rbplot`), the admin adapters'
option names, and the map pack file format.

New in 0.7 and still settling in the same way: the live-chart payload and Turbo Stream
action, `fig.ask` answer fields, the vision prompt and `Rbplot.from_image` options, the
story-mode markup, the `@rbplot/wasm` JavaScript API, `Rbplot::Share`, and the generated
dashboard and digest templates. The PDF/A, PDF/UA and font options of `to_pdf` and
`Rbplot.report` are public API.

Behaviour change in 0.7: `Rbplot.from_spec` no longer reads local files named as a
choropleth `map:` (a security fix). Register such files with `Rbplot::Geo.register`, or
pass `allow_files: true` for specs you wrote yourself.

Packaging change after 0.7.0: maps (`Rbplot::Geo`, `choropleth`, `geo_scatter`,
`geo_hexbin`, `dot_density`, `cartogram`, `tiles` and the bundled boundaries) moved to the
`rbplot-maps` gem, and the admin-panel adapters (`Rbplot::Admin`) to `rbplot-admin`. Both
are released in lockstep with `rbplot` (same version, exact dependency) and are loaded
automatically when installed. This is not an API change: with the gem added, every method,
option, Chart Spec type and CLI command works as before. Without it, those calls raise
`Rbplot::MissingExtensionError` naming the gem to add, and `Rbplot.validate_spec` reports
the same message for map series.

Not public: anything under `Rbplot::Backends`, `Rbplot::Artist`, `Rbplot::Agent`
internals not listed in the signatures, private methods, and the exact pixels of
the default themes (visual defaults improve between releases; golden-image tests
pin them per release).

## Deprecations

1. A deprecated method or option keeps working for at least one minor release (and
   until the next major after 1.0).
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
