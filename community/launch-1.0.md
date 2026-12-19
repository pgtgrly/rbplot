# Launching rbplot 1.0: drafts

Drafts to adapt and post after the gems are on RubyGems. Every number here was measured on
the machine that built the release; re-run `ruby benchmarks/million.rb` and
`ruby benchmarks/arena/run.rb` on yours before quoting them.

## Ruby Weekly (one paragraph)

**rbplot 1.0**: charts in pure Ruby with no runtime dependencies. SVG, PNG, PDF/A,
interactive HTML and WebGL from one figure; Chartkick-compatible helpers drawn on the
server; a linter that flags misleading charts (and works on Vega-Lite specs too); a JSON
chart format and an MCP server for AI agents. A million points render in about 0.6 s.
https://pranavgarg.in/rbplot/

## r/ruby

**Title:** rbplot 1.0: plotting in pure Ruby (SVG/PNG/PDF, Rails helpers, a chart linter)

I've been building a plotting library that doesn't shell out to Python, Node or a headless
browser. 1.0 is out today.

- `fig.save("chart.png")` renders in pure Ruby, the same pixels on every machine; PDF/A and
  accessible PDF are checked with veraPDF.
- In Rails, `line_chart Order.group_by_day(:created_at).count` works like Chartkick but
  draws on the server, so the same chart goes into emails and PDFs.
- `fig.lint` reports cropped baselines, hidden missing values, mixed units and personal
  data in labels; `fig.verify` checks every value was drawn and every bar is to scale.
- Large data: a million-point scatter becomes a density image in about 0.6 s.

Complex scripts (Devanagari, Arabic, Thai) need the system HarfBuzz library. The 100-recipe
cookbook runs in your browser via ruby.wasm, and you can edit any recipe in place.

Feedback I'd value most: real Rails apps where a chart looks wrong. Docs:
https://pranavgarg.in/rbplot/ Source: https://github.com/pgtgrly/rbplot

## Rails forum (Show and Tell)

**Title:** Server-side charts for Rails: rbplot 1.0, with Chartkick-compatible helpers

If you use Chartkick but want charts in mailers and PDFs, or don't want a JavaScript chart
library in the bundle: rbplot 1.0 renders the same helpers to SVG on the server. Add the gem,
set `config.rbplot.chartkick = true`, and keep your views. URL data sources load through a
signed `<turbo-frame>`; `refresh:` reloads it. The migration guide lists what's identical
and what differs: https://pranavgarg.in/rbplot/guides/from-chartkick.html

## Show HN

**Title:** Show HN: rbplot – a plotting library in pure Ruby, with a chart linter

rbplot draws charts in Ruby with no dependencies: SVG, PNG, PDF/A, interactive HTML,
WebGL. Two parts may interest people outside Ruby:

1. A linter for charts. `Rbplot::Critic.analyze` takes a Vega-Lite spec (or an rbplot
   chart) and reports perceptual, accessibility, data-integrity, time-axis, statistical,
   unit and privacy problems, with a corrected spec. A verification manifest separates
   exhaustively checked properties (every value drawn, bars to scale, extremes kept when
   downsampling) from heuristic ones.
2. An "Arena": the same 18 charts drawn by rbplot, matplotlib and Vega-Lite with their
   defaults, scored on checkable properties, with blind voting on the site. Adapters are
   two-argument scripts, so any library can join.

https://pranavgarg.in/rbplot/features/arena.html
