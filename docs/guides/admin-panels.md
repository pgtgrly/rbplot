# Charts in admin panels

rbplot plugs into the admin and BI tools Rails teams already run. Each adapter is defined
at boot when its gem is present; nothing else to configure.

## The shared core

Everything below goes through `Rbplot::Admin.chart`, which accepts anything SQL-shaped and
picks a chart the way Blazer does:

| Columns | Chart |
|---|---|
| time, number(s) | line per number column |
| time, text, number | one line per text value |
| text, number(s) | bars (grouped for several numbers) |
| text, text, number | grouped bars |
| text, number named `pie` | pie |
| number, number | scatter |
| latitude and longitude columns | points on a world map |

```ruby
Rbplot::Admin.chart(Order.group_by_week(:created_at).sum(:total), title: "Revenue")
Rbplot::Admin.chart(ActiveRecord::Base.connection.select_all(sql))
Rbplot::Admin.chart(Signup.group(:plan).group_by_day(:created_at).count)   # line per plan
```

Inputs: groupdate Hashes (`{ day => n }` and `{ [day, plan] => n }`), `ActiveRecord::Result`,
relations, Blazer results, arrays of hashes or rows. Results with more than 20,000 points
switch to the WebGL widget; pass `interactive: false` for static SVG.

## ActiveAdmin

ActiveAdmin views are Arbre, and rbplot adds an `rbplot` component:

```ruby
ActiveAdmin.register_page "Dashboard" do
  content do
    columns do
      column do
        panel "Orders" do
          rbplot Order.group_by_day(:created_at, last: 30).count, title: "Orders per day"
        end
      end
      column do
        panel "Revenue by plan" do
          rbplot Subscription.group(:plan).sum(:mrr), title: "MRR", yformatter: :currency
        end
      end
    end
  end
end
```

It works in sidebars and `show` pages too, anywhere Arbre runs.

## Avo

A field type, `rbplot_chart`. Show pages get the chart, index pages a sparkline, and forms
leave it out:

```ruby
class Avo::Resources::Shop < Avo::BaseResource
  def fields
    field :name, as: :text
    field :sales, as: :rbplot_chart, chart: :bar, title: "Sales by month" do
      record.orders.group_by_month(:created_at, last: 12).sum(:total)
    end
  end
end
```

## Administrate

A field class, `Administrate::Field::RbplotChart`, with show, index (sparkline) and form
partials included in the gem:

```ruby
class ShopDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    name: Field::String,
    sales: Field::RbplotChart.with_options(
      title: "Sales by month",
      getter: ->(field) { field.resource.orders.group_by_month(:created_at).sum(:total) }
    )
  }.freeze

  SHOW_PAGE_ATTRIBUTES = %i[name sales].freeze
  COLLECTION_ATTRIBUTES = %i[name sales].freeze
end
```

## Blazer

Blazer draws its own charts in the browser. rbplot charts the same queries where Blazer
can't reach: emails, PDF reports, Slack images, your own pages.

```ruby
query = Blazer::Query.find_by!(name: "Weekly signups")
fig = Rbplot::Admin::Blazer.figure(query)            # runs it on its data source
SignupMailer.with(png: fig.to_png).weekly.deliver_later

Rbplot::Admin::Blazer.chart("SELECT city, latitude, longitude FROM stores")   # map
Rbplot.report(title: "Weekly") { |r| r.figure(fig) }.save("weekly.pdf")
```
