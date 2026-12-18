# Maps and network graphs

## Choropleths

Bundled boundaries (Natural Earth, public domain): `:world` (countries), `:india`
(states and union territories) and `:usa` (states, with Alaska and Hawaii inset). Keys
can be names, ISO codes, or state codes.

```ruby
fig, ax = Rbplot.subplots(figsize: [8, 4.5])
ax.title = "Population (millions)"
ax.choropleth({ "India" => 1428, "CHN" => 1425, "us" => 335, "Brazil" => 216 }, cmap: :viridis)

fig2, ax2 = Rbplot.subplots(figsize: [5, 5.5])
ax2.choropleth({ "Kerala" => 96, "Bihar" => 70, "IN-MH" => 84 }, map: :india, cmap: :blues)
ax2.geo_scatter([77.2, 72.88], [28.61, 19.07], label: "Metros")
```

`choropleth` returns the series; `series.unmatched` lists keys that matched no region,
which catches spelling differences.

Disputed borders follow Natural Earth's default worldview. For official maps, bring your
own GeoJSON:

```ruby
ax.choropleth(values, map: "districts.geojson", key: "district_name", projection: :mercator)
```

Projections: `:equal_earth` (default for the world), `:mercator`, `:equirectangular`.

## Network graphs

```ruby
edges = [["api", "db"], ["api", "cache"], ["web", "api"], ["worker", "db"], ["cron", "worker"]]
fig, ax = Rbplot.subplots
ax.title = "Service dependencies"
ax.network(edges, directed: true, labels: true)
```

Layout is deterministic for a given `seed:`. Nodes are coloured by community and sized by
degree, and labels avoid each other.
