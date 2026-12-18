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

## Official boundaries and worldviews

Disputed borders follow Natural Earth's default, de facto view. Natural Earth also publishes
each country's own legal view of its borders, and rbplot ships all 33 of them:

```ruby
ax.choropleth(literacy, map: :india, worldview: :ind)   # India's official map
ax.choropleth(gdp, worldview: :chn)                     # the world as China's maps show it
Rbplot.configure { |c| c.worldview = :ind }             # every map in the app
Rbplot::Geo.worldviews                                  # { "ARG" => "Argentina", ... }
```

With `worldview: :ind`, the India map follows the Survey of India: Ladakh includes Aksai
Chin, Gilgit-Baltistan, the Shaksgam valley and Siachen, and Jammu and Kashmir includes
the area administered by Pakistan, each drawn as one state without internal seams.

The bundled data is simplified for charts. For more detail, download the optional pack once
(about 3.6 MB, checked against a SHA-256 in the gem) and ask for it:

```bash
rbplot maps install medium      # or Rbplot::Geo.install_pack(:medium)
rbplot maps list                # what is bundled and installed
```

```ruby
ax.choropleth(values, map: :india, worldview: :ind, detail: :medium)
```

Packs live in `~/.local/share/rbplot/maps` (`RBPLOT_MAPS_PATH` to change it). For servers
without internet access, `rbplot maps install medium --url /path/to/rbplot-maps-medium.json`.

## Your own boundaries

GeoJSON (a Hash, a JSON string or a path) and ESRI shapefiles work directly, so official
files from a government portal need no conversion:

```ruby
ax.choropleth(values, map: "districts.geojson", key: "district_name", projection: :mercator)
ax.choropleth(values, map: "Census_2011/2011_Dist.shp", key: "DISTRICT")
```

Register them once to use a name everywhere, including in Chart Spec JSON:

```ruby
Rbplot::Geo.register(:districts, "data/districts.shp", key: "DISTRICT")
ax.choropleth(values, map: :districts)
```

Shapefiles must be in longitude/latitude (WGS84). `rbplot maps geojson file.shp` converts
one to GeoJSON.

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
