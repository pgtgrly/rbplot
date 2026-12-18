# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "open3"
require "tmpdir"
require "rbplot"

class TestAgentInterop < Minitest::Test
  JP = Rbplot::Agent::JsonPatch

  # --- RFC 6902 -------------------------------------------------------------

  def test_rfc6902_appendix_examples
    assert_equal({ "foo" => "bar", "baz" => "qux" }, JP.apply({ "foo" => "bar" }, [{ "op" => "add", "path" => "/baz", "value" => "qux" }]))
    assert_equal({ "foo" => %w[bar qux baz] }, JP.apply({ "foo" => %w[bar baz] }, [{ "op" => "add", "path" => "/foo/1", "value" => "qux" }]))
    assert_equal({ "foo" => "bar" }, JP.apply({ "baz" => "qux", "foo" => "bar" }, [{ "op" => "remove", "path" => "/baz" }]))
    assert_equal({ "foo" => %w[bar baz] }, JP.apply({ "foo" => %w[bar qux baz] }, [{ "op" => "remove", "path" => "/foo/1" }]))
    assert_equal({ "baz" => "boo", "foo" => "bar" }, JP.apply({ "baz" => "qux", "foo" => "bar" }, [{ "op" => "replace", "path" => "/baz", "value" => "boo" }]))
    moved = JP.apply({ "foo" => { "bar" => "baz", "waldo" => "fred" }, "qux" => { "corge" => "grault" } },
                     [{ "op" => "move", "from" => "/foo/waldo", "path" => "/qux/thud" }])
    assert_equal({ "foo" => { "bar" => "baz" }, "qux" => { "corge" => "grault", "thud" => "fred" } }, moved)
    assert_equal({ "foo" => %w[bar baz] }, JP.apply({ "foo" => ["bar"] }, [{ "op" => "add", "path" => "/foo/-", "value" => "baz" }]))
    assert_equal({ "a/b" => 2, "m~n" => 1 }, JP.apply({ "a/b" => 1, "m~n" => 1 }, [{ "op" => "replace", "path" => "/a~1b", "value" => 2 }]))
    assert_raises(JP::Error) { JP.apply({ "baz" => "qux" }, [{ "op" => "test", "path" => "/baz", "value" => "bar" }]) }
    assert_raises(JP::Error) { JP.apply({ "foo" => "bar" }, [{ "op" => "add", "path" => "/baz/bat", "value" => "qux" }]) }
  end

  def test_patch_is_atomic_and_figures_rebuild
    fig, ax = Rbplot.subplots
    ax.title = "ARR"
    ax.bar(%w[Q1 Q2], [1, 2])
    spec = fig.to_spec
    assert_raises(Rbplot::SpecError) { Rbplot.patch(spec, [{ "op" => "replace", "path" => "/title", "value" => "x" }, { "op" => "remove", "path" => "/nope" }]) }
    assert_equal "ARR", spec[:title] || spec["title"]
    updated = Rbplot.patch(fig, [{ "op" => "replace", "path" => "/title", "value" => "Revenue" },
                                 { "op" => "add", "path" => "/series/-", "value" => { "type" => "line", "x" => [0, 1], "y" => [1.5, 2.5] } }])
    assert_equal "Revenue", updated.axes.first.title
    assert_equal 2, updated.axes.first.series.size
  end

  def test_mcp_refine_accepts_json_patch
    out = Rbplot.execute_tool("rbplot_render", { "spec" => { "title" => "A", "series" => [{ "type" => "bar", "x" => %w[a b], "y" => [1, 2] }] }, "format" => "svg" })
    fid = out[:data][:figure_id]
    refined = Rbplot.execute_tool("rbplot_refine", { "figure_id" => fid, "format" => "svg", "auto_fix" => false,
                                                     "ops" => [{ "op" => "replace", "path" => "/title", "value" => "Patched" }] })
    assert refined[:ok], refined.inspect
    assert_includes refined[:data][:svg].to_s + refined.to_s, "Patched"
  end

  # --- Vega-Lite --------------------------------------------------------------

  def vl_bar
    { "data" => { "values" => [{ "a" => "A", "b" => 28 }, { "a" => "B", "b" => 55 }, { "a" => "C", "b" => 43 }] },
      "mark" => "bar", "title" => "Sales",
      "encoding" => { "x" => { "field" => "a", "type" => "nominal" }, "y" => { "field" => "b", "type" => "quantitative" } } }
  end

  def test_vega_lite_import_covers_common_shapes
    fig = Rbplot.from_vega_lite(vl_bar)
    assert_equal "Sales", fig.axes.first.title
    assert_equal [28.0, 55.0, 43.0], fig.axes.first.series.first.values

    tx = [{ "r" => "EU", "v" => 3 }, { "r" => "EU", "v" => 4 }, { "r" => "US", "v" => 5 }]
    agg = Rbplot.from_vega_lite({ "data" => { "values" => tx }, "mark" => "bar",
                                  "encoding" => { "x" => { "field" => "r", "type" => "nominal" }, "y" => { "field" => "v", "aggregate" => "sum", "type" => "quantitative" } } })
    assert_equal [7.0, 5.0], agg.axes.first.series.first.values

    layered = Rbplot.from_vega_lite({ "data" => { "values" => [{ "x" => 1, "y" => 2 }, { "x" => 2, "y" => 3 }] },
                                      "encoding" => { "x" => { "field" => "x", "type" => "quantitative" }, "y" => { "field" => "y", "type" => "quantitative" } },
                                      "layer" => [{ "mark" => "line" }, { "mark" => "point" }] })
    assert_equal 2, layered.axes.first.series.size

    concat = Rbplot.from_vega_lite({ "data" => vl_bar["data"], "hconcat" => [vl_bar.except("data", "title"), vl_bar.except("data", "title").merge("mark" => "point")] })
    assert_equal 2, concat.subplots_list.size
  end

  def test_vega_lite_errors_point_at_the_problem
    err = assert_raises(Rbplot::SpecError) { Rbplot.from_vega_lite(vl_bar.merge("data" => { "url" => "cars.json" })) }
    assert_equal "$.data", err.diagnostics.first[:path]
    err = assert_raises(Rbplot::SpecError) { Rbplot.from_vega_lite(vl_bar.merge("mark" => "geoshape")) }
    assert_match(/bar/, err.diagnostics.first[:suggestion])
  end

  def test_vega_lite_export
    fig, ax = Rbplot.subplots
    ax.plot([1, 2, 3], [3, 1, 2], label: "visits")
    ax.bar(%w[a b c], [1, 2, 3])
    vl = fig.to_vega_lite
    assert_equal Rbplot::Agent::VegaLite::SCHEMA, vl["$schema"]
    assert_equal %w[line bar], vl["layer"].map { |l| l["mark"] }
    assert_equal({ "x" => 1, "y" => 3, "series" => "visits" }, vl["layer"][0]["data"]["values"][0])
    roundtrip = Rbplot.from_vega_lite(Rbplot.from_vega_lite(vl_bar).to_vega_lite)
    assert_equal [28.0, 55.0, 43.0], roundtrip.axes.first.series.first.values
  end

  def test_mcp_render_accepts_vega_lite
    out = Rbplot.execute_tool("rbplot_render", { "vega_lite" => vl_bar, "format" => "svg" })
    assert out[:ok], out.inspect
  end

  # --- Misleading-chart checks ---------------------------------------------------

  def codes(fig)
    fig.critique.issues.map(&:code)
  end

  def test_misleading_chart_checks
    f, a = Rbplot.subplots
    a.bar(%w[a b], [10, 1000])
    a.set_yscale(:log)
    assert_includes codes(f), :log_scale_bars
    assert_includes f.to_svg, "<svg", "bars on a log axis still render"

    f, a = Rbplot.subplots
    a.area([1, 2, 3], [50, 52, 55])
    a.set_ylim(48, 56)
    assert_includes codes(f), :area_truncated_baseline

    f, a = Rbplot.subplots
    a.plot([1, 3, 2, 4, 5], [1, 2, 3, 4, 5])
    assert_includes codes(f), :unsorted_line_x

    f, a = Rbplot.subplots
    a.pie({ "a" => 40, "b" => 35, "c" => 15 })
    assert_includes codes(f), :pie_shares_do_not_sum

    f, a = Rbplot.subplots
    days = (0...100).map { |d| Time.utc(2025, 1, 1) + d * 86_400 }
    a.plot(days, (0...100).to_a)
    a.set_xlim(days[10], days[20])
    assert_includes codes(f), :cropped_time_range

    f, a = Rbplot.subplots
    a.title = "Fine"
    a.plot([1, 2, 3], [1, 2, 3])
    refute(codes(f).any? { |c| %i[unsorted_line_x log_scale_bars].include?(c) })
  end

  # --- from-python --------------------------------------------------------------

  PY = <<~PY
    import numpy as np
    import matplotlib.pyplot as plt

    x = np.linspace(0, 10, 50)
    fig, ax = plt.subplots(figsize=(6, 3))
    ax.plot(x, np.sin(x), 'r--', label='sin', linewidth=2)
    ax.set_title('Wave')
    ax.set_xlim(0, 10)
    for i in range(2):
        ax.axhline(i * 0.5, color='gray', linestyle='--')
    ax.legend()
    plt.savefig(OUT, dpi=200)
    print(len([v * 2 for v in range(3)]))
  PY

  def test_from_python_translates_and_runs
    result = Rbplot::Translate::Python.convert(PY)
    assert_empty result.warnings
    assert_includes result.code, 'ax.plot(x, x.map { |v| Math.sin(v) }, "r--", label: "sin", linewidth: 2)'
    assert_includes result.code, 'ax.title = "Wave"'
    Dir.mktmpdir do |dir|
      png = File.join(dir, "wave.png")
      code = result.code.sub("OUT", png.inspect)
      out, err, status = Open3.capture3(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e", code)
      assert status.success?, err
      assert_equal "3", out.strip
      assert_equal [1200, 600], File.binread(png).byteslice(16, 8).unpack("N2"), "dpi=200 doubles the pixel size"
    end
  end

  def test_from_python_flags_what_it_cannot_translate
    result = Rbplot::Translate::Python.convert("df = pd.read_csv('x.csv')\nplt.plot([1, 2])\n")
    assert_equal 1, result.warnings.size
    assert_includes result.code, "# TODO(rbplot): df = pd.read_csv('x.csv')"
    assert_includes result.code, "plt.plot([1, 2])"
  end

  def test_css_and_matplotlib_color_names
    assert_equal "#808080", Rbplot::Color.resolve("gray")
    assert_equal "#1f77b4", Rbplot::Color.resolve("tab:blue")
    assert_equal "#ff7f0e", Rbplot::Color.resolve("C1")
    assert_equal "#d3d3d3", Rbplot::Color.resolve(:lightgray)
  end

  # --- Benchmark harness ------------------------------------------------------------

  def test_nl2chart_reference_answers_score_full_marks
    require_relative "../benchmarks/nl2chart/run"
    %w[rbplot vega_lite].each do |fmt|
      results = NL2Chart::TASKS.map { |t| NL2Chart.score(t, fmt, t["reference"][fmt]) }
      total, report = NL2Chart.summarize(results)
      assert_equal 1.0, total, "#{fmt}:\n#{report}"
    end
  end
end
