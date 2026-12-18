# frozen_string_literal: true

require "minitest/autorun"
require "rexml/document"
require "rbplot"

class TestSecurity < Minitest::Test
  EVIL = %(<script>alert("x")</script><img src=x onerror=alert(1)> & "quoted" 'single').freeze

  def evil_figure
    fig, ax = Rbplot.subplots
    fig.suptitle(EVIL)
    ax.title = EVIL
    ax.xlabel = EVIL
    ax.ylabel = EVIL
    ax.bar([EVIL, "ok"], [1, 2], label: EVIL, show_values: true)
    ax.annotate(EVIL, xy: [0, 1])
    ax.legend
    fig
  end

  def test_svg_escapes_all_user_text
    svg = evil_figure.to_svg
    refute_match(/<script/i, svg)
    refute_match(/<img/i, svg)
    refute_match(/onerror=/i, svg.gsub("onerror=alert(1)&gt;", ""))
    REXML::Document.new(svg) # well-formed XML
  end

  def test_interactive_html_has_only_its_own_script
    html = evil_figure.to_interactive_html(nonce: "abc")
    assert_equal 1, html.scan(/<script/i).size
    refute_includes html, "<img"
    assert_equal 2, html.scan('nonce="abc"').size
  end

  def test_tooltip_and_href_templates_are_escaped_in_the_payload
    fig, ax = Rbplot.subplots
    ax.plot([1, 2], [3, 4], tooltip: "</script><script>alert(1)</script>", href: "javascript:alert(1)")
    html = fig.to_interactive_html
    assert_equal 1, html.scan(/<script/i).size, "template must not close the widget script"
  end

  def test_specs_cannot_reach_arbitrary_methods
    err = assert_raises(Rbplot::SpecError) do
      Rbplot.from_spec({ "series" => [{ "type" => "instance_eval", "x" => ["system('id')"] }] })
    end
    assert_match(/type/, err.message)
    assert_raises(Rbplot::SpecError) { Rbplot.from_spec({ "series" => [{ "type" => "send", "x" => [1] }] }) }
  end

  def test_dashboard_escapes_data
    html = Rbplot.dashboard([{ name: EVIL, v: 1 }]) { |d| d.table(columns: %i[name v]) }.to_html
    refute_includes html, "<img"
    assert_equal 1, html.scan(/<script/i).size
  end
end

class TestDeprecation < Minitest::Test
  def setup
    Rbplot::Deprecation.reset!
    @prev = ENV.fetch("RBPLOT_DEPRECATIONS", nil)
  end

  def teardown
    ENV["RBPLOT_DEPRECATIONS"] = @prev
  end

  def test_warns_once_with_replacement
    ENV["RBPLOT_DEPRECATIONS"] = "warn"
    _, err = capture_io do
      2.times { Rbplot.deprecate("ax.old_thing", use: "ax.new_thing", removal: "0.7") }
    end
    assert_equal 1, err.scan("[rbplot] ax.old_thing is deprecated and will be removed in 0.7; use ax.new_thing instead.").size
  end

  def test_raise_and_silent_modes
    ENV["RBPLOT_DEPRECATIONS"] = "raise"
    assert_raises(Rbplot::Deprecation::Error) { Rbplot.deprecate("x") }
    ENV["RBPLOT_DEPRECATIONS"] = "0"
    assert_silent { Rbplot.deprecate("y") }
  end

  def test_signatures_are_current
    out = `#{RbConfig.ruby} #{File.expand_path('../script/generate_rbs.rb', __dir__)} --check 2>&1`
    assert $?.success?, out
  end
end

# Chart specs come from people and models: they must not read local files or write outside
# the working directory.
class TestSpecFileAccess < Minitest::Test
  def spec_with_map(map)
    JSON.generate({ schema: "rbplot.spec.v1", series: [{ type: "choropleth", values: { "a" => 1 }, map: map }] })
  end

  def test_specs_cannot_read_files_through_map
    Dir.mktmpdir do |dir|
      secret = File.join(dir, "secret.geojson")
      File.write(secret, "TOP-SECRET-CONTENT not json")
      err = assert_raises(Rbplot::InvalidDataError) { Rbplot.from_spec(spec_with_map(secret)) }
      refute_includes err.message, "TOP-SECRET"
      assert_includes err.message, "Rbplot::Geo.register"
      err = assert_raises(Rbplot::InvalidDataError) { Rbplot.from_spec(spec_with_map(secret), allow_files: true) }
      refute_includes err.message, "TOP-SECRET", "parse errors never echo file contents"
    end
  end

  def test_inline_geojson_and_registered_maps_still_work
    square = { type: "FeatureCollection", features: [{ type: "Feature", properties: { name: "Sq" },
                                                      geometry: { type: "Polygon", coordinates: [[[0, 0], [1, 0], [1, 1], [0, 1], [0, 0]]] } }] }
    assert_kind_of Rbplot::Figure, Rbplot.from_spec(spec_with_map(JSON.generate(square)))
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sq.geojson")
      File.write(path, JSON.generate(square))
      Rbplot::Geo.register(:test_square, path)
      assert_includes Rbplot.from_spec(spec_with_map("test_square")).to_svg, "<svg"
    end
  end

  def test_mcp_output_path_stays_in_the_working_directory
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        tools = Rbplot::Agent::Tools
        spec = { schema: "rbplot.spec.v1", series: [{ type: "line", y: [1, 2, 3] }] }
        ok = tools.execute("rbplot_render", { "spec" => spec, "format" => "svg", "output_path" => "chart.svg" })
        assert ok[:ok], ok[:error]
        assert File.exist?(File.join(dir, "chart.svg"))
        bad = tools.execute("rbplot_render", { "spec" => spec, "format" => "svg", "output_path" => "../escape.svg" })
        refute bad[:ok], "writing outside the folder is refused"
        assert_includes bad[:error], "output_path must be inside"
        refute File.exist?(File.join(File.dirname(dir), "escape.svg"))
      end
    end
  end
end
