# rbplot-admin

Charts for admin panels and BI tools with [rbplot](https://github.com/pgtgrly/rbplot):
ActiveAdmin (Arbre), Avo, Administrate and Blazer.

```ruby
# Gemfile
gem "rbplot"
gem "rbplot-admin"
```

In a Rails app that is all: rbplot's Railtie loads this gem at boot, and the adapters are
defined once ActiveAdmin, Avo or Administrate have loaded. Elsewhere, `Rbplot::Admin` loads
it on first use (or `require "rbplot/admin"`).

```ruby
Rbplot::Admin.chart(Order.group_by_week(:created_at).sum(:total), title: "Revenue")

# ActiveAdmin / Arbre
rbplot Order.group_by_day(:created_at).count, title: "Orders"
# Avo
field :revenue, as: :rbplot_chart, chart: :line do record.revenue_by_day end
# Administrate
revenue: Field::RbplotChart.with_options(getter: ->(f) { f.resource.revenue_by_day })
# Blazer
Rbplot::Admin::Blazer.chart(Blazer::Query.find(1))
```

The chart kind follows Blazer's rules (time and numbers make a line, text and numbers bars,
two numbers a scatter); latitude/longitude columns make a map when
[rbplot-maps](../rbplot-maps) is installed, and a plain scatter otherwise.

rbplot-admin is released with rbplot and requires the same version. MIT licensed.
