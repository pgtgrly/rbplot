# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "open3"
require "rbconfig"

# The core gem on its own: rbplot-maps and rbplot-admin are not on the load path (a
# subprocess without RubyGems or Bundler, so an installed copy can't leak in either).
#   bundle exec rake test:core
class TestCoreWithoutExtensions < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)
  GEM_MESSAGE = 'needs the rbplot-maps gem. Add gem "rbplot-maps" to your Gemfile.'

  SCRIPT = <<~'RUBY'
    require "json"
    require "rbplot"
    def attempt
      { "ok" => yield.class.name }
    rescue Exception => e # rubocop:disable Lint/RescueException
      { "class" => e.class.name, "message" => e.message, "rbplot_error" => e.is_a?(Rbplot::Error) }
    end

    out = {}

    fig, ax = Rbplot.subplots(width: 400, height: 300)
    ax.plot([1, 2, 3], [2, 4, 3], label: "a")
    ax.bar(%w[x y], [3, 5])
    ax.network([%w[a b], %w[b c]])
    out["svg"] = fig.to_svg.start_with?("<svg")
    out["png"] = fig.to_png.byteslice(1, 3)
    out["spec_roundtrip"] = Rbplot.from_spec(fig.to_spec).axes.first.series.length
    out["auto"] = Rbplot.auto({ "A" => 1, "B" => 2 }).to_svg.include?("<svg")
    out["vega_lite"] = Rbplot.from_vega_lite(fig.to_vega_lite).axes.length
    out["features"] = $LOADED_FEATURES.grep(%r{rbplot/(geo|maps|admin)\b})
    out["geo_defined"] = defined?(Rbplot::Geo).inspect
    out["admin_defined"] = defined?(Rbplot::Admin).inspect

    _, map_ax = Rbplot.subplots
    out["methods"] = Rbplot::Extensions::MAP_METHODS.to_h do |m|
      args = { choropleth: [{ "India" => 1 }], geo_scatter: [[1], [2]], geo_hexbin: [[1], [2]],
               dot_density: [{ "India" => 1 }], cartogram: [{ "India" => 1 }], tiles: [] }.fetch(m)
      [m, attempt { map_ax.public_send(m, *args) }]
    end
    out["geo"] = attempt { Rbplot::Geo.worldviews }
    out["choropleth_series"] = attempt { Rbplot::Artist::ChoroplethSeries }
    out["admin"] = attempt { Rbplot::Admin.chart({ "a" => 1 }) }
    out["admin_available"] = Rbplot::Extensions.available?(:admin)
    out["unknown_constant"] = attempt { Rbplot::NoSuchThing }

    map_spec = { series: [{ type: "choropleth", values: { "India" => 1 }, map: "world" }] }
    out["types_known"] = Rbplot::Agent::Calls::TYPES.values_at(:choropleth, :tiles, :geo_hexbin)
    out["validate"] = Rbplot.validate_spec(map_spec)
    out["from_spec"] = attempt { Rbplot.from_spec(map_spec) }
    out["from_spec_json"] = attempt { Rbplot.from_spec(JSON.generate(axes: [{ series: [{ type: "cartogram", values: { "India" => 1 } }] }])) }
    out["tool"] = Rbplot.execute_tool("rbplot_render", { "spec" => JSON.parse(JSON.generate(map_spec)) })
    puts JSON.generate(out)
  RUBY

  def self.core_only_run(test)
    # --disable-gems: no RubyGems, so neither Bundler's path gems nor installed extension gems load.
    env = { "RUBYOPT" => nil, "RUBYLIB" => nil, "BUNDLE_GEMFILE" => nil, "BUNDLE_BIN_PATH" => nil }
    out, err, status = Open3.capture3(env, RbConfig.ruby, "--disable-gems", "-W1", "-I", LIB, "-e", SCRIPT)
    test.assert status.success?, "core-only subprocess failed:\n#{err}\n#{out}"
    [JSON.parse(out.lines.last), err]
  end

  class << self
    attr_accessor :core_run
  end

  # One subprocess for all the tests below.
  def result
    (self.class.core_run ||= self.class.core_only_run(self)).first
  end

  def test_core_loads_and_draws
    assert result["svg"]
    assert_equal "PNG", result["png"]
    assert_equal 3, result["spec_roundtrip"]
    assert result["auto"]
    assert_equal 1, result["vega_lite"]
    assert_empty result["features"], "no extension files are loaded"
    assert_equal "nil", result["geo_defined"]
    assert_equal "nil", result["admin_defined"]
  end

  def test_map_methods_name_the_gem
    Rbplot::Extensions::MAP_METHODS.each do |m|
      err = result["methods"][m.to_s]
      assert_equal "Rbplot::MissingExtensionError", err["class"], m
      assert err["rbplot_error"], "MissingExtensionError is an Rbplot::Error"
      assert_equal "#{m} #{GEM_MESSAGE}", err["message"]
    end
    assert_equal "Rbplot::Geo #{GEM_MESSAGE}", result["geo"]["message"]
    assert_equal "Rbplot::Artist::ChoroplethSeries #{GEM_MESSAGE}", result["choropleth_series"]["message"]
    assert_equal "NameError", result["unknown_constant"]["class"]
  end

  def test_specs_with_maps_name_the_gem
    assert_equal %w[choropleth tiles geo_hexbin], result["types_known"]
    diag = result["validate"].first
    assert_equal "$.series[0].type", diag["path"]
    assert_equal "choropleth #{GEM_MESSAGE}", diag["message"]
    assert_equal 1, result["validate"].length, "known type, not an unknown-type diagnostic"
    assert_equal "Rbplot::MissingExtensionError", result["from_spec"]["class"]
    assert_equal "choropleth #{GEM_MESSAGE}", result["from_spec"]["message"]
    assert_equal "cartogram #{GEM_MESSAGE}", result["from_spec_json"]["message"]
    refute result["tool"]["ok"]
    assert_includes result["tool"]["error"], "choropleth #{GEM_MESSAGE}"
  end

  def test_admin_absent
    refute result["admin_available"]
    assert_equal "Rbplot::Admin needs the rbplot-admin gem. Add gem \"rbplot-admin\" to your Gemfile.",
                 result["admin"]["message"]
  end

  def test_no_warnings
    result
    warnings = self.class.core_run.last
    assert_empty warnings.lines.grep(/warning/), warnings
  end

  # In this process the extensions are on the load path, and load on first use.
  def test_extensions_load_on_first_use
    assert Rbplot::Extensions.available?(:maps)
    assert Rbplot::Extensions.available?(:admin)
    assert_kind_of Module, Rbplot::Geo
    order = Rbplot::Axes.ancestors
    assert_operator order.index(Rbplot::Axes::MapPlots), :<, order.index(Rbplot::Axes::MapLoader),
                    "the gem's methods take over from the stand-ins"
  end
end
