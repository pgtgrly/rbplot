# frozen_string_literal: true

# Fuzz targets for rbplot's parsers of untrusted input. Each takes raw bytes; raising one of
# the target's expected errors is a clean rejection, anything else is a bug.
#   ruby fuzz/run.rb spec 60                       # pure-Ruby mutation fuzzer, 60 seconds
#   fuzz/ruzzy.sh spec -max_total_time=600         # coverage-guided, with ruzzy + libFuzzer
$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
Dir[File.expand_path("../gems/*/lib", __dir__)].each { |dir| $LOAD_PATH.unshift(dir) } # rbplot-maps
require "rbplot"
require "rbplot/maps" # the GeoJSON, shapefile and dBASE parsers
require "json"
require "tmpdir"

module FuzzTargets
  Target = Struct.new(:name, :expected, :call, keyword_init: true)

  CLEAN = [Rbplot::Error, JSON::ParserError].freeze

  def self.with_file(ext, data)
    Dir.mktmpdir("rbplot-fuzz") do |dir|
      path = File.join(dir, "input.#{ext}")
      File.binwrite(path, data)
      yield path
    end
  end

  TARGETS = {
    # Chart Spec JSON -> figure -> SVG (as an MCP client or LLM would send it).
    "spec" => Target.new(name: "spec", expected: CLEAN, call: lambda do |data|
      return if data.bytesize > 64_000

      Rbplot.from_spec(data.dup.force_encoding("UTF-8")).to_svg
    end),
    # Vega-Lite JSON -> figure -> SVG.
    "vega_lite" => Target.new(name: "vega_lite", expected: CLEAN, call: lambda do |data|
      return if data.bytesize > 64_000

      parsed = JSON.parse(data.dup.force_encoding("UTF-8"))
      Rbplot.from_vega_lite(parsed).to_svg
    end),
    # Inline GeoJSON map -> features -> choropleth SVG.
    "geojson" => Target.new(name: "geojson", expected: CLEAN, call: lambda do |data|
      return if data.bytesize > 64_000

      Rbplot::Geo.restrict_sources do
        feats = Rbplot::Geo.load_geojson(data.dup.force_encoding("UTF-8"), nil)
        fig, ax = Rbplot.subplots
        ax.choropleth(feats.to_h { |f| [f.name.to_s, 1.0] }, map: data.dup.force_encoding("UTF-8"))
        fig.to_svg
      end
    end),
    # ESRI shapefile geometry (.shp).
    "shapefile" => Target.new(name: "shapefile", expected: [Rbplot::Error], call: lambda do |data|
      with_file("shp", data) { |path| Rbplot::Geo::Shapefile.read(path) }
    end),
    # dBASE attribute tables (.dbf).
    "dbf" => Target.new(name: "dbf", expected: [Rbplot::Error], call: lambda do |data|
      with_file("dbf", data) { |path| Rbplot::Geo::Shapefile.read_dbf(path) }
    end),
    # TrueType fonts: parse, outline a few glyphs, subset.
    "truetype" => Target.new(name: "truetype", expected: [Rbplot::Error], call: lambda do |data|
      font = Rbplot::Fonts::TrueType.new(data)
      gids = (0...[font.num_glyphs, 8].min).to_a
      gids.each { |g| font.polygons(g) }
      Rbplot::Fonts::TrueType.new(font.subset(gids))
    end)
  }.freeze

  # Runs one input; returns nil on success or clean rejection, the exception otherwise.
  def self.check(target, data)
    target.call.call(data)
    nil
  rescue *target.expected
    nil
  rescue StandardError, SystemStackError, NoMemoryError => e
    e
  end
end
