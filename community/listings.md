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

## MCP Registry (registry.modelcontextprotocol.io)

`server.json` at the repository root describes the MCP server (`rbplot mcp`, stdio) in the
official registry format (schema 2025-12-11): the RubyGems package `rbplot`, started with
`gem exec rbplot mcp`, and the optional `RBPLOT_MCP_OUTPUT_DIR`. It validates against the
published schema. Bump both `version` fields with each release (test/test_arena.rb checks
they match `Rbplot::VERSION`).

Publishing is done by the maintainer, not by CI:

```bash
brew install mcp-publisher      # or download a release from github.com/modelcontextprotocol/registry
mcp-publisher login github      # proves ownership of the io.github.pgtgrly/ namespace
mcp-publisher publish           # reads ./server.json
```

Caveat: the official registry accepts packages only from npm, PyPI, NuGet, crates.io,
OCI registries (Docker Hub, GHCR, ...) and MCPB release files, and checks that each package
names the server (npm: `mcpName` in package.json; OCI: an `io.modelcontextprotocol.server.name`
label). A `rubygems` package passes the schema, but RubyGems is not on the registry's
published list, so expect `publish` to refuse it. Until RubyGems is supported, publish an OCI image (for example
`ghcr.io/pgtgrly/rbplot-mcp`, running `rbplot mcp`, with the label
`io.modelcontextprotocol.server.name="io.github.pgtgrly/rbplot"`) and add it to `packages`
as `{"registryType": "oci", "identifier": "ghcr.io/pgtgrly/rbplot-mcp:0.7.0", "transport": {"type": "stdio"}}`.
Directories that read `server.json` directly (and MCP clients configured by hand) can use
the file as it is.
