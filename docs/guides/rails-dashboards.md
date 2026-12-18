# Dashboards in Rails

Server-rendered charts with no JavaScript build. Everything below works in a stock
Rails app after `bundle add rbplot --github pgtgrly/rbplot`.

## 1. Set up

```bash
bin/rails generate rbplot:install --theme=adaptive
```

This writes `config/initializers/rbplot.rb` (default theme) and, if your app uses
Stimulus, `app/javascript/controllers/rbplot_brush_controller.js`.

## 2. A chart straight from ActiveRecord

```erb
<%= rbplot_line_chart(Order.group_by_day(:created_at).sum(:total),
                      title: "Revenue per day", yformatter: :currency) %>
```

`group_by_day` comes from the groupdate gem. Its `ActiveSupport::TimeWithZone` keys carry
the zone, so date ticks fall on local midnights.

For grouped totals, let the database do the work:

```ruby
@chart = Rbplot.grammar(Order.where(created_at: 90.days.ago..), title: "Revenue by plan")
               .mark(:bar)
               .encode(x: :plan, y: :total, aggregate: :sum, yformatter: :currency)
# runs SELECT plan, SUM(total) ... GROUP BY plan; rows are never loaded
```

```erb
<%= raw @chart.to_figure.to_html %>
```

## 3. Interactive charts that drive Turbo

```erb
<div data-controller="rbplot-brush" data-rbplot-brush-frame-value="orders">
  <%= rbplot_interactive_chart(link: "orders") { |fig, ax| ax.plot(@days, @totals) } %>
</div>
<%= turbo_frame_tag "orders", src: orders_path %>
```

Drag across the chart to zoom: ticks are recomputed, and the controller reloads the
`orders` frame with `?xmin=…&xmax=…`. Read them in the controller (date axes send Unix
seconds):

```ruby
range = Time.zone.at(params[:xmin].to_f)..Time.zone.at(params[:xmax].to_f) if params[:xmin]
@orders = Order.where(created_at: range || 30.days.ago..)
```

Charts rendered with the same `link:` zoom together.

## 4. Components and caching

```erb
<%= render Rbplot::Rails::ChartComponent.new(interactive: true) { |fig, ax| ax.bar(@labels, @values) } %>
```

Rendering is deterministic, so a figure's spec digest makes a good cache key:

```erb
<% cache fig.cache_key do %>
  <%= raw fig.to_html %>
<% end %>
```

## 5. A cross-filtering dashboard in one call

```erb
<%= rbplot_dashboard(@rows, title: "Revenue") do |d|
  d.filter(:region)
  d.kpi("Total", :total, agg: :sum, format: :currency)
  d.bar(x: :plan, y: :total)
  d.line(x: :month, y: :total)
  d.table(columns: %i[month region plan total])
end %>
```

Strict CSP works out of the box: the helpers pass `content_security_policy_nonce` to the
inline script and style.
