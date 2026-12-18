# Ecosystem listings

## Avo (avohq.io, "Plugins and integrations")

**rbplot**: charts for Avo resource pages, rendered in Ruby. rbplot adds an `rbplot_chart`
field type (`field :revenue, as: :rbplot_chart, chart: :line do ... end`) that draws a chart
from any scope or groupdate result, with a sparkline on index pages; it picks the chart kind
from the column types, as Blazer does, and switches to WebGL for large results. No JavaScript
build. https://pranavgarg.in/rbplot/guides/admin-panels.html

## ActiveAdmin (activeadmin.info, "Plugins")

**rbplot**: charts inside ActiveAdmin dashboards and panels in pure Ruby. An Arbre component,
`rbplot Order.group_by_day(:created_at).count, title: "Orders"`, works in panels, sidebars and
dashboards; it needs no asset pipeline changes. https://pranavgarg.in/rbplot/guides/admin-panels.html

## Administrate (thoughtbot/administrate wiki, "Plugins")

**rbplot**: a `Field::RbplotChart` field (`revenue: Field::RbplotChart.with_options(chart: :line,
getter: ->(field) { field.resource.revenue_by_day })`): show pages get the chart, index pages a
sparkline, rendered server-side as SVG with alt text.

## The Ruby Toolbox ("Graphing" and "Data visualization")

**rbplot**: pure-Ruby plotting: SVG, PNG, PDF/A, interactive HTML and WebGL from one figure,
with Rails helpers, an MCP server for agents, and an optional C accelerator.

## awesome-ruby ("Graphing" section, one line)

- [rbplot](https://github.com/pgtgrly/rbplot) - Pure-Ruby plotting: SVG, PNG, PDF and interactive charts, Rails helpers and a chart spec for LLMs.
