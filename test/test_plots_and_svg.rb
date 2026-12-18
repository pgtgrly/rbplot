# frozen_string_literal: true

require_relative "test_helper"

class TestPlotsAndSvg < Minitest::Test
  def test_line_plot_with_format_string_step_and_nan_gaps
    fig, ax = Rbplot.subplots(1, 1, figsize: [7, 4])
    ax.plot([1, 2, 3, 4, 5], [10, 20, Float::NAN, 40, 50], "r--o", label: "Series A")
    ax.plot([1, 2, 3, 4, 5], [5, 15, 25, 20, 35], step: :post, label: "Step B")
    ax.title = "Line & Step Test"
    ax.xlabel = "X"
    ax.ylabel = "Y"
    ax.legend(loc: :upper_left)

    doc = assert_valid_svg(fig.to_svg)
    assert_includes fig.to_svg, "Line &amp; Step Test"
    assert_includes fig.to_svg, "Series A"
    assert_includes fig.to_svg, "Step B"
    refute_empty doc.get_elements("//path")
    refute_empty doc.get_elements("//circle")
  end

  def test_marker_rendered_when_only_marker_type_or_color_given
    # Regression test: 2018 Line only drew markers if marker_size != :default
    fig, ax = Rbplot.subplots
    ax.line([1, 2, 3], [4, 5, 6], marker_type: :diamond, marker_color: :red)
    doc = assert_valid_svg(fig.to_svg)
    refute_empty doc.get_elements("//polygon")
  end

  def test_scatter_with_colormap_and_colorbar
    fig, ax = Rbplot.subplots
    ax.scatter([1, 2, 3, 4, 5], [2, 4, 1, 5, 3], c: [10, 20, 30, 40, 50], cmap: :plasma, s: [4, 6, 8, 10, 12])
    ax.colorbar(true, label: "Intensity")
    svg = fig.to_svg
    doc = assert_valid_svg(svg)
    refute_empty doc.get_elements("//linearGradient")
    assert_includes svg, "Intensity"
  end

  def test_bar_and_barh_with_negative_values_anchored_at_zero
    fig, (ax1, ax2) = Rbplot.subplots(1, 2, figsize: [10, 4])
    ax1.bar({ "Q1" => 24, "Q2" => -12, "Q3" => 48, "Q4" => 0 }, label: "Net")
    ax2.barh({ "Ruby" => 90, "Python" => 85, "Rust" => 78 })
    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Q1"
    assert_includes svg, "Ruby"
    # Verify negative bar data bounds include -12..48
    bounds = ax1.series.first.data_bounds
    assert_equal(-12.0, bounds[:ymin])
    assert_equal(48.0, bounds[:ymax])
  end

  def test_stacked_bar_fixes_symbol_edge_color_and_cycles_over_20_series
    # Regression test: 2018 StackedBar crashed with NameError on symbol bar_edge_color
    # and crashed when >20 series exceeded CONTRASTING_COLORS
    rows = Array.new(22) { [1, 2, 3] }
    fig, ax = Rbplot.subplots
    ax.stacked_bar(rows, bar_edge_color: :black, bar_edge: true)
    assert_valid_svg(fig.to_svg)

    # Verify baseline starts cleanly at 0 (not shifted down by padding)
    bounds = ax.series.first.data_bounds
    assert_equal 0.0, bounds[:ymin]
    assert_equal 66.0, bounds[:ymax]
  end

  def test_stacked_bar_z_histogram_area_boxplot_candlestick_errorbar
    fig, axes = Rbplot.subplots(2, 3, figsize: [12, 7], theme: :matplotlib)
    axes[0][0].stacked_bar_z([[12, 4, 53], [4, 34, 8], [20, 9, 31]], labels: %w[A B C])
    axes[0][1].hist([1, 2, 2, 3, 3, 3, 4, 4, 5, 6, 7, 7, 8], bins: 6, density: true)
    axes[0][2].fill_between([1, 2, 3, 4], [10, 15, 13, 20], [6, 9, 8, 12], label: "95% CI")
    axes[1][0].boxplot({ "Control" => [10, 12, 13, 14, 15, 22], "Variant" => [14, 16, 17, 19, 20, 21] })
    axes[1][1].candlestick([10, 15, 24, 18], [20, 25, 30, 18], [5, 13, 15, 3], [15, 24, 18, 4])
    axes[1][2].errorbar([1, 2, 3, 4], [10, 14, 12, 18], yerr: [1.5, 2.0, 1.0, 2.5], xerr: 0.2)

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "95% CI"
    assert_includes svg, "Control"
  end

  def test_heatmap_and_pie_and_donut
    fig, (ax1, ax2) = Rbplot.subplots(1, 2, figsize: [10, 4.5])
    ax1.heatmap([[1.0, 0.5, -0.2], [0.5, 1.0, 0.3], [-0.2, 0.3, 1.0]],
                cmap: :coolwarm, annotate: true, xticklabels: %w[A B C], yticklabels: %w[A B C])
    ax2.pie({ "Direct" => 45, "Organic" => 35, "Referral" => 20 }, donut: 0.55, explode: [0.05, 0, 0])
    ax2.legend(true, loc: :outside_right)

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Direct"
    assert_includes svg, "45%"
  end

  def test_twinx_log_scale_reference_lines_and_annotations
    fig, ax = Rbplot.subplots(1, 1, theme: :dark)
    ax.plot([1, 2, 3, 4, 5], [10, 100, 1_000, 10_000, 100_000], label: "Requests")
    ax.set_yscale(:log)
    ax.axhline(1_000, label: "Baseline", color: :amber)
    ax.axvspan(2, 3, color: :sky_blue, alpha: 0.2)
    ax.annotate("Traffic spike", xy: [4, 10_000], xytext: [2.5, 30_000])

    ax2 = ax.twinx
    ax2.plot([1, 2, 3, 4, 5], [0.2, 0.4, 0.35, 0.8, 0.6], color: :coral, label: "Error %")
    ax2.ylabel = "Error Rate"

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Traffic spike"
    assert_includes svg, "Error Rate"
    assert_includes svg, "Requests"
    assert_includes svg, "Error %"
  end

  def test_edge_cases_constant_single_point_empty_and_non_mutating_rerender
    # Empty figure
    assert_valid_svg(Rbplot::Figure.new.to_svg)

    # Constant y and single point (used to raise FloatDomainError in 2018!)
    fig, ax = Rbplot.subplots
    ax.plot([1, 2, 3], [5, 5, 5])
    assert_valid_svg(fig.to_svg)

    fig2, ax2 = Rbplot.subplots
    ax2.scatter([42], [42])
    assert_valid_svg(fig2.to_svg)

    # Positive-only data should NOT be forcibly pinned to 0
    fig3, ax3 = Rbplot.subplots
    ax3.plot([100, 110, 120], [500, 520, 540])
    xlim = ax3.compute_limits(:x)
    ylim = ax3.compute_limits(:y)
    assert_operator xlim[0], :>, 90
    assert_operator ylim[0], :>, 490

    # Adding data after first render updates limits cleanly (no stale mutated state)
    fig3.to_svg
    ax3.plot([200], [900])
    assert_operator ax3.compute_limits(:x)[1], :>=, 200
    assert_operator ax3.compute_limits(:y)[1], :>=, 900
  end

  def test_xss_escaping_and_unique_defs_ids_across_figures
    fig1, ax1 = Rbplot.subplots
    ax1.plot([1, 2], [3, 4])
    ax1.title = %(<script>alert("xss")</script> & 'safe')
    svg1 = fig1.to_svg
    assert_valid_svg(svg1)
    refute_includes svg1, "<script>"
    assert_includes svg1, "&lt;script&gt;"

    fig2, ax2 = Rbplot.subplots
    ax2.plot([1, 2], [3, 4])
    svg2 = fig2.to_svg

    id1 = svg1[/clipPath id="([^"]+)"/, 1]
    id2 = svg2[/clipPath id="([^"]+)"/, 1]
    refute_nil id1
    refute_nil id2
    refute_equal id1, id2
  end

  def test_export_formats_svg_html_data_uri_iruby_and_save
    fig, ax = Rbplot.subplots(title: "Export Test")
    ax.plot([1, 2, 3], [2, 4, 9])

    assert_valid_svg(fig.to_svg)
    assert_includes fig.to_html, %(<div class="rbplot-chart">)
    assert_match(/\Adata:image\/svg\+xml;base64,[A-Za-z0-9+\/=]+\z/, fig.to_data_uri)
    mime, body = fig.to_iruby
    assert_equal "image/svg+xml", mime
    assert_valid_svg(body)

    Dir.mktmpdir do |dir|
      path = File.join(dir, "chart.svg")
      fig.save(path)
      assert File.exist?(path)
      assert_valid_svg(File.read(path))
    end
  end
end
