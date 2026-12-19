# rbplot for Python

A thin Python client for [rbplot](https://github.com/pgtgrly/rbplot), a chart engine written
in Ruby. Charts are described as Chart Spec v1 documents (plain dicts) and drawn by the
`rbplot` command-line tool, so Python gets the same SVG, PNG, PDF and HTML output, the same
themes, and the same chart checks as Ruby, with nothing reimplemented.

The package has no Python dependencies. pandas is optional and only imported when you pass a
DataFrame.

## Install

rbplot itself needs Ruby 3.1 or later:

```sh
gem install rbplot
pip install ./packages/python      # from a checkout of the rbplot repository
```

The client runs `rbplot` from your `PATH`. To use another command, for example a checkout of
the repository, set `RBPLOT_CMD`:

```sh
export RBPLOT_CMD="ruby -I/src/rbplot/lib -I/src/rbplot/gems/rbplot-maps/lib /src/rbplot/exe/rbplot"
```

If neither is available you get `rbplot.RbplotNotFound`, with these instructions in the
message.

## Render a chart

```python
import rbplot

spec = {
    "schema": "rbplot.spec.v1",
    "title": "Monthly active riders",
    "subtitle": "Thousands, 2026",
    "series": [
        {"type": "line", "x": ["Jan", "Feb", "Mar", "Apr"], "y": [410, 452, 498, 560], "label": "Nairobi"},
        {"type": "line", "x": ["Jan", "Feb", "Mar", "Apr"], "y": [380, 371, 402, 455], "label": "Bogotá"},
    ],
}

svg = rbplot.render(spec)                    # str
png = rbplot.render(spec, format="png")      # bytes
pdf = rbplot.render(spec, format="pdf")      # bytes
html = rbplot.render(spec, format="html")    # str, interactive
open("riders.svg", "w").write(svg)
```

`rbplot.schema()` returns the JSON Schema for Chart Spec v1. An invalid spec raises
`rbplot.RbplotError`; its `diagnostics` list says what is wrong and how to fix it.

## From pandas

`from_pandas` turns a DataFrame into a spec that uses the spec's `data`/`mark`/`encode` form.
Only the columns the chart uses are sent; timestamps become ISO 8601 text and NaN becomes null.

```python
import pandas as pd
import rbplot

df = pd.read_csv("air_quality.csv", parse_dates=["date"])   # date, city, pm25
spec = rbplot.from_pandas(df, "line", x="date", y="pm25", hue="city",
                          title="PM2.5 in Delhi, Lagos and Mexico City")
rbplot.render(spec, format="png")
```

Marks: `line`, `area`, `bar`, `barh`, `scatter`, `hist`, `kde`, `boxplot`, `violin`,
`regplot`, `pie`. A Series works too (`from_pandas(s, "bar")` uses the index for x).
`from_rows` does the same for a list of dicts.

## Check a chart

`lint` runs rbplot's Critic on a Chart Spec or on a Vega-Lite spec from another tool
(perception, accessibility, layout, data integrity, mixed units, personal data in labels) and
returns a score, diagnostics and a corrected spec:

```python
report = rbplot.lint(vega_lite_spec)        # detected from "$schema" or "mark"/"encoding"
print(report["score"], [d["code"] for d in report["diagnostics"]])
```

`verify` returns the verification manifest: whether every value was drawn, scales are
monotonic, bars are proportional from zero, and the geometry stays on the canvas.

```python
manifest = rbplot.verify(spec)
assert manifest["passed"]
```

## Recommend a chart

```python
rows = [{"month": "2026-01-01", "exports": 8.1}, {"month": "2026-02-01", "exports": 8.6}, ...]
rec = rbplot.recommend(rows, intent="trend")
rec["candidates"][0]       # the best chart type and why
rbplot.render(rec["spec"])   # the recommended chart, ready to draw
```

Intents include `trend`, `comparison`, `distribution`, `relationship` and `composition`.

## Many calls: a session

Each module-level call starts Ruby once. For many charts, keep one `rbplot mcp` server running
and talk to it over JSON-RPC:

```python
with rbplot.Session() as s:
    for city in ["Accra", "Jakarta", "São Paulo"]:
        svg = s.render(city_spec(city))
    dark = s.refine([{"op": "set_theme", "theme": "dark"}])   # edits the last figure
    png = s.render(spec, format="png", scale=2)               # HiDPI
    s.lint(vega_lite=vl_spec)
    s.describe(spec)["alt_text"]
    s.call("rbplot_compare", {"specs": [spec_a, spec_b]})      # any MCP tool by name
```

`s.tools()` lists every tool the server offers.

## Tests

```sh
pip install pytest pandas
RBPLOT_CMD="ruby -I../../lib -I../../gems/rbplot-maps/lib ../../exe/rbplot" PYTHONPATH=src pytest
```

## License

MIT
