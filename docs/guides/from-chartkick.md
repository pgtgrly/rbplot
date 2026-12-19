# Coming from Chartkick

rbplot ships Chartkick's helpers: `line_chart`, `pie_chart`, `column_chart`, `bar_chart`,
`area_chart`, `scatter_chart`, `geo_chart` and `timeline`, with the same data shapes and
options. The difference is where the chart is drawn: Chartkick hands your data to Chart.js
(or Google Charts, or Highcharts) in the browser; rbplot draws an SVG on the server. The
page gets a finished chart with no JavaScript, so the same view works in emails, PDFs,
Turbo Stream updates and with scripts turned off.

Migrating is a gem swap. Views stay as they are.

## 1. Swap the gem

```ruby
# Gemfile
# gem "chartkick"
gem "rbplot", github: "pgtgrly/rbplot"
```

Remove the Chartkick JavaScript: the `chartkick` and `Chart.bundle` pins in
`config/importmap.rb`, the `import "chartkick"` lines in `app/javascript/application.js`
(or the `//= require` lines with Sprockets), and the `chartkick`/`chart.js` packages if you
installed them with a JavaScript bundler.

## 2. Turn the helpers on

The helpers are off until you ask for them, so an app that still has the chartkick gem is
not affected by installing rbplot. Either set a flag:

```ruby
# config/application.rb
config.rbplot.chartkick = true
```

or require them at the top of your existing initializer:

```ruby
# config/initializers/chartkick.rb
require "rbplot/chartkick"

Chartkick.options = {
  height: "400px",
  colors: ["#b00", "#666"]
}
```

With the chartkick gem gone, rbplot defines a small `Chartkick` module so
`Chartkick.options` (and `Hash#chart_json` / `Array#chart_json`) keep working. If the
chartkick gem is still loaded, rbplot prints one warning and leaves its helpers alone.

`Rbplot::Chartkick.options` is the same hash, for new code.

## 3. What stays the same

```erb
<%= line_chart User.group_by_day(:created_at).count %>
<%= pie_chart Goal.group(:name).count, donut: true %>
<%= column_chart Task.group_by_hour_of_day(:created_at, format: "%l %P").count %>
<%= bar_chart Shirt.group(:size).sum(:price), prefix: "$", thousands: "," %>
<%= area_chart Visit.group_by_minute(:created_at).maximum(:load_time) %>
<%= scatter_chart City.pluck(:size, :population) %>
<%= geo_chart Medal.group(:country).count %>
<%= timeline [["Washington", "1789-04-29", "1797-03-03"], ["Adams", "1797-03-03", "1801-03-03"]] %>
<%= line_chart Feat.group(:goal_id).group_by_week(:created_at).count %>
<%= line_chart [{name: "Workout", data: {"2026-01-01" => 3}}, {name: "Call parents", data: {"2026-01-01" => 5}}] %>
```

Data shapes, as in Chartkick:

- a Hash `{x => y}` or an Array of `[x, y]` pairs: one series;
- an Array of series hashes `{name:, data:, color:}` (string or symbol keys), each series
  also taking `points:`, `curve:` and `dataset:`;
- a Hash with two-element Array keys, `{[series, x] => y}`, as `group(:a).group_by_day(:b)`
  returns: one series per first key;
- a String: a URL (see below).

The x axis is typed the way chartkick.js types it: all numbers make a number axis; all
dates (`Date`, `Time`, `DateTime`, `ActiveSupport::TimeWithZone`, or strings like
`"2026-01-01"`) make a date axis; anything else is a list of categories. Column and bar
charts always use categories (dates are labelled `Jan 5`, `Mar 2026` and so on). Pass
`discrete: true` or `xtype: "string"` / `"number"` / `"datetime"` to choose.

`min` defaults to 0 when no value is negative; pass `min: nil` to let the axis decide.
Series are drawn with a legend at the top when there is more than one; a single series has
no legend unless you pass `legend: true`. Lines are curved and show their points, as in
Chart.js; above 60 points per series the point markers are left off unless you pass
`points: true`.

## 4. Options

| Option | Chartkick | rbplot |
| --- | --- | --- |
| `id`, `width`, `height` | Container size, e.g. `"500px"`, `"100%"` | Same. Defaults `100%` × `300px`. A relative width draws at 760 px and scales the SVG to the container. |
| `min`, `max` | Value axis range | Same (the x axis on bar charts) |
| `xmin`, `xmax` | x range (Chart.js) | Same, for date and number axes |
| `colors` | Series colours | Same; one colour per bar for a single-series column or bar chart |
| `stacked` | Stacked columns and bars | Columns, bars, lines and areas |
| `discrete`, `xtype` | Category axis | Same |
| `label` | Single series name | Same |
| `title`, `xtitle`, `ytitle` | Titles | Same |
| `legend` | `true`, `false`, `"top"`, `"bottom"`, `"left"`, `"right"` | Same. `"left"` puts the legend inside the plot, top left. |
| `donut` | Donut pie | Same |
| `prefix`, `suffix`, `thousands`, `decimal` | Number format | Same, on axis ticks and value labels |
| `precision`, `round`, `zeros` | Tooltip number format | Applied to value labels (`data_labels: true`); axis ticks are not rounded, as in Chartkick |
| `bytes` | `1.5 MB` | Same; byte axes step in halves of the largest unit |
| `curve`, `points` | Line shape | Same, per chart or per series |
| `dataset` | Chart.js dataset options | `borderWidth`, `borderDash`, `borderColor`, `pointRadius` and `tension: 0` are used; others are ignored |
| `download` | PNG download button | A "Download" link to the SVG; `filename:` and `background:` are honoured |
| `empty`, `messages: {empty:}` | Message for no data | Same (default "No data") |
| `loading` | Message while a URL loads | Same |
| `refresh` | Reload URL data every n seconds | Same, for URL data sources |
| `html` | Container template | Same placeholders; `%{loading}` is replaced by the chart |
| `library`, `adapter`, `defer`, `code`, `content_for`, `nonce` | JavaScript settings | Accepted and ignored |

Options only rbplot has:

| Option | Effect |
| --- | --- |
| `theme:` | Any rbplot theme, e.g. `:adaptive` (follows the reader's light or dark mode), `:dark`. Default: `Rbplot::Rails.default_theme`. |
| `interactive: true` | The interactive SVG widget: hover readout, legend toggles, zoom. Adds an inline script (CSP nonce handled). |
| `data_labels: true` | Values printed on columns and bars, using `prefix`, `suffix`, `round` and the rest. |
| `format: :png` | An `<img>` with a PNG instead of inline SVG. |
| `map:`, `cmap:` | `geo_chart`: another bundled map (e.g. `:india`) and colour scale (e.g. `:blues`). |

## 5. What differs

**No client-side tooltips by default.** Hovering a point shows the browser's native
tooltip (each mark has an SVG `<title>`), not a Chart.js popup. Pass `interactive: true`
for a crosshair readout, or use the `rbplot_interactive_chart` helper.

**No JavaScript API.** `Chartkick.charts["id"].updateData(...)` has no equivalent: redraw
on the server instead. Each chart's wrapper `<div>` carries its `id`, so a Turbo Stream can
replace it:

```ruby
Turbo::StreamsChannel.broadcast_replace_to(
  "dashboard", target: "signups",
  html: Rbplot::Chartkick.line_chart(User.group_by_day(:created_at).count, id: "signups")
)
```

**URL data sources need Turbo and a one-line controller change.** Chartkick fetches a
String data source as JSON in the browser. rbplot writes a `<turbo-frame>` whose `src` is
your URL plus a signed token holding the chart type and options; Turbo loads it and the
endpoint answers with the drawn chart. Change `render json:` to `render_chartkick`:

```ruby
class ChartsController < ApplicationController
  def completed_tasks
    render_chartkick Task.group_by_day(:completed_at).count
    # was: render json: Task.group_by_day(:completed_at).count
  end
end
```

```erb
<%= line_chart completed_tasks_charts_path, refresh: 60 %>
```

`render_chartkick` answers the frame request with the chart and any other request with
Chartkick's JSON, so other clients of the endpoint keep working. `refresh: 60` reloads the
frame every minute with a few lines of inline script (no library). Turbo comes with Rails 7
and later through turbo-rails; on a page without Turbo the frame keeps showing its loading
message. Outside Rails, answer with `Rbplot::Chartkick::Remote.frame(data, params["_rbplot_chart"])`.

**Emails work.** In a mailer view the helpers attach the chart as an inline PNG and
emit an `<img src="cid:...">` with alt text, which Gmail, Outlook and Apple Mail show:

```erb
<%# app/views/report_mailer/weekly.html.erb %>
<%= line_chart @signups, title: "Signups this week" %>
```

**The SVG scales with its container.** With a relative width the chart is drawn at 760 px
wide and scaled to fit, text included. In a narrow column, give a pixel width
(`width: "360px"`) so the chart is laid out for that size.

**`geo_chart` uses rbplot's maps.** Countries match by name or ISO code; the names Google's
GeoChart uses ("United States", "UK", "Czech Republic") are mapped to the map's own. The
`colors:` option takes an rbplot colour scale name; other values are ignored.

**`timeline` rows** are `[label, start, end]`, or `[row, bar label, start, end]` to put
several labelled bars in one row.

## 6. Outside Rails

```ruby
require "rbplot/chartkick"

Rbplot::Chartkick.line_chart({ "2026-01-01" => 2, "2026-01-02" => 3 }, prefix: "$")
# => "<div id=\"chart-1\" class=\"rbplot-chartkick\" ...><svg ...>...</svg></div>"

# Sinatra
helpers Rbplot::Chartkick::Helper
```
