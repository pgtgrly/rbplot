# frozen_string_literal: true

# Writes the seed corpus for each fuzz target into fuzz/corpus/ (run once; output is committed).
require "fileutils"
require "json"
require "date"
require_relative "targets"
require_relative "../examples/cookbook/recipes"

dir = File.expand_path("corpus", __dir__)
write = lambda do |target, name, data|
  FileUtils.mkdir_p(File.join(dir, target))
  File.binwrite(File.join(dir, target, name), data)
end

# Specs: a spread of cookbook recipes, kept small.
Cookbook::RECIPES.each do |r|
  next if %w[datashade imshow surface wireframe dot-density world-choropleth india-states cartogram points-on-map geo-hexbin calendar].include?(r.slug)

  json = JSON.generate(r.figure.to_spec)
  write.call("spec", "#{r.slug}.json", json) if json.bytesize < 6_000
end
write.call("spec", "grammar.json", JSON.generate({ schema: "rbplot.spec.v1", data: [{ m: "Jan", v: 3 }, { m: "Feb", v: 5 }],
                                                   mark: "bar", encode: { x: "m", y: "v" } }))

square = ->(x, y, s) { [[x, y], [x + s, y], [x + s, y + s], [x, y + s], [x, y]] }
geo = { type: "FeatureCollection", features: [
  { type: "Feature", id: "A", properties: { name: "Alpha", iso_a3: "ALP" }, geometry: { type: "Polygon", coordinates: [square.call(0, 0, 4), square.call(1, 1, 1)] } },
  { type: "Feature", properties: { NAME: "Beta" }, geometry: { type: "MultiPolygon", coordinates: [[square.call(5, 5, 2)], [square.call(9, 0, 1)]] } }
] }
write.call("geojson", "two.json", JSON.generate(geo))
write.call("geojson", "pack.json", JSON.generate({ format: "rbplot-map/1", features: [{ name: "P", keys: ["p"], rings: [[[0, 0, 1, 0, 1, 1]]] }] }))

write.call("vega_lite", "bar.json", JSON.generate({ "$schema" => "https://vega.github.io/schema/vega-lite/v5.json",
                                                    data: { values: [{ a: "x", b: 3 }, { a: "y", b: 5 }] },
                                                    mark: "bar", encoding: { x: { field: "a", type: "nominal" }, y: { field: "b", type: "quantitative" } } }))
write.call("vega_lite", "line.json", JSON.generate({ data: { values: [{ t: "2025-01-01", v: 1 }, { t: "2025-02-01", v: 4 }] },
                                                     mark: { type: "line", point: true },
                                                     encoding: { x: { field: "t", type: "temporal" }, y: { field: "v", type: "quantitative", aggregate: "sum" } } }))

# A two-record polygon shapefile and its attribute table.
recs = [[square.call(0, 0, 4), square.call(1, 1, 1).reverse], [square.call(5, 5, 2)]]
shp_records = recs.map.with_index do |rings, i|
  pts = rings.flatten(1)
  parts = []
  rings.inject(0) { |acc, r| parts << acc; acc + r.length }
  content = [5].pack("V") + [0.0, 0.0, 7.0, 7.0].pack("E4") + [rings.length, pts.length].pack("VV") + parts.pack("V*") + pts.flatten.map(&:to_f).pack("E*")
  [i + 1, content.bytesize / 2].pack("NN") + content
end
body = shp_records.join
write.call("shapefile", "two.shp", [9994, 0, 0, 0, 0, 0, (100 + body.bytesize) / 2].pack("N7") + [1000, 5].pack("VV") + [0.0, 0.0, 7.0, 7.0, 0, 0, 0, 0].pack("E8") + body)
fields = [["NAME", "C", 12], ["POP", "N", 8]]
dbf = +[3, 124, 1, 1, 2, 32 + 32 * fields.length + 1, 21].pack("CCCCVvv") + ("\x00" * 20)
fields.each { |n, t, l| dbf << n.ljust(11, "\x00") << t << ("\x00" * 4) << [l, 0].pack("CC") << ("\x00" * 14) }
dbf << "\r" << " Alpha       " << "     120" << " Beta        " << "       7" << "\x1A"
write.call("dbf", "two.dbf", dbf.b)

# A subset of an installed font, if there is one (fonts are not committed).
if (font = Rbplot::Fonts.latin_font)
  write.call("truetype", "subset.ttf", font.subset([font.glyph_id("a"), font.glyph_id("o")]))
end
puts Dir[File.join(dir, "*", "*")].group_by { |f| File.basename(File.dirname(f)) }.map { |k, v| "#{k}: #{v.length}" }.join(", ")
