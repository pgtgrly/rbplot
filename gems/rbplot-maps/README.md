# rbplot-maps

Maps for [rbplot](https://github.com/pgtgrly/rbplot), in pure Ruby: choropleths, points and
hexbins at longitude/latitude, dot-density maps, cartograms and slippy-map tiles, with
bundled world, India and USA boundaries (Natural Earth, public domain) and each country's
official worldview for disputed borders.

```ruby
# Gemfile
gem "rbplot"
gem "rbplot-maps"
```

That is all: rbplot loads this gem the first time a map method or `Rbplot::Geo` is used.

```ruby
fig, ax = Rbplot.subplots
ax.choropleth({ "Kerala" => 96, "Bihar" => 70 }, map: :india, worldview: :ind)
ax.geo_scatter([72.88, 77.21], [19.07, 28.61], s: 40)
fig.save("india.svg")
```

Also `geo_hexbin`, `dot_density`, `cartogram` and `tiles`, Chart Spec series of the same
types, GeoJSON and shapefile boundaries (`map: "districts.geojson"`, `Rbplot::Geo.register`)
and the `rbplot maps` CLI (`list`, `install medium`, `geojson`).

rbplot-maps is released with rbplot and requires the same version. Without it, map calls
raise `Rbplot::MissingExtensionError` saying to add this gem. MIT licensed.
