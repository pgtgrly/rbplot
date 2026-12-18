# frozen_string_literal: true

require "json"
require "stringio"
require_relative "test_helper"

class TestV2SotaBeyondMatplotlib < Minitest::Test
  # --- 1. Extended Unicode VectorFont & 2x Retina HiDPI PNG ---

  def test_vector_font_international_currency_and_greek_and_2x_retina_png
    %w[€ £ ₹ ¥ α β γ δ Δ μ π σ Σ θ λ Φ Ω ≤ ≥ ≠ ≈ ∞ √ ÷ ← ↑ → ↓].each do |ch|
      adv, strokes = Rbplot::Backends::VectorFont.glyph(ch)
      assert_operator adv, :>, 0.0, "Missing advance width for #{ch}"
      refute_empty strokes, "Missing vector strokes for #{ch}"
    end

    fig, ax = Rbplot.subplots(1, 1, width: 420, height: 260, theme: :impeccable)
    ax.title = "Revenue € / £ / ₹ — μ ± 2σ"
    ax.plot([1, 2, 3, 4], [10, 22, 18, 31], label: "Δ = +210%")

    png_1x = fig.to_png(native: false, scale: 1)
    png_2x = fig.to_png(native: false, scale: 2)
    assert_equal "\x89PNG\r\n\x1A\n".b, png_2x.byteslice(0, 8)
    w1, h1 = png_1x.byteslice(16, 8).unpack("NN")
    w2, h2 = png_2x.byteslice(16, 8).unpack("NN")
    assert_equal [420, 260], [w1, h1]
    assert_equal [840, 520], [w2, h2]
  end

  # --- 2. Adaptive Light/Dark CSS-Variable SVG Theme ---

  def test_adaptive_theme_emits_css_custom_properties_for_dark_mode
    fig, ax = Rbplot.subplots(1, 1, width: 640, height: 380, theme: :adaptive)
    ax.title = "Adaptive Light/Dark Chart"
    ax.ylabel = "Requests"
    ax.area([1, 2, 3, 4], [10, 25, 19, 34], label: "Traffic")

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "prefers-color-scheme:dark"
    assert_includes svg, "var(--rbp-bg"
    assert_includes svg, "var(--rbp-c0"
    assert fig.critique.passed?
  end

  # --- 3. Plotly-Grade Zero-CDN Interactive HTML (Snapping Tooltips + Brush Zoom + CSV) ---

  def test_interactive_html_v2_embeds_snapping_points_brush_and_csv
    fig, ax = Rbplot.subplots(1, 1, width: 720, height: 400)
    ax.title = "Interactive Telemetry"
    ax.plot([1, 2, 3, 4, 5], [100, 140, 135, 190, 240], label: "API")
    html = fig.to_interactive_html.to_s

    assert_includes html, "rp-tooltip"
    assert_includes html, "rp-csv"
    assert_includes html, "rbplot:brush"
    assert_includes html, "findNearest"
    assert_includes html, '"label":"API"'
  end

  # --- 4. 8 Better-Than-Matplotlib Plot Types + FacetGrid ---

  def test_sankey_treemap_cohort_bullet_fan_ml_and_facet
    # Sankey
    f_sk, ax_sk = Rbplot.subplots(figsize: [7.8, 4.2])
    ax_sk.title = "Revenue Flow"
    ax_sk.sankey([["Organic", "Trial", 400], ["Paid", "Trial", 250], ["Trial", "Pro", 320], ["Trial", "Churn", 330]])
    assert_valid_svg(f_sk.to_svg)
    assert_equal "sankey", f_sk.to_spec[:series].first[:type]
    assert f_sk.critique.passed?

    # Treemap
    f_tm, ax_tm = Rbplot.subplots(figsize: [7.2, 4.0])
    ax_tm.title = "Cloud Spend"
    ax_tm.treemap({ "Compute" => 440, "DB" => 260, "Storage" => 150, "CDN" => 90 })
    assert_valid_svg(f_tm.to_svg)
    assert_equal "treemap", f_tm.to_spec[:series].first[:type]
    assert f_tm.critique.passed?

    # Cohort Retention Triangle
    f_ch, ax_ch = Rbplot.subplots(figsize: [7.4, 3.8])
    ax_ch.title = "Monthly Retention"
    ax_ch.cohort_heatmap({
      "Jan 26" => { size: 420, values: [100, 74, 62, 55] },
      "Feb 26" => { size: 510, values: [100, 78, 67] },
      "Mar 26" => { size: 590, values: [100, 81] }
    })
    svg_ch = f_ch.to_svg
    assert_valid_svg(svg_ch)
    assert_includes svg_ch, "74%"
    assert f_ch.critique.passed?

    # Stephen Few Bullet Chart
    f_bl, ax_bl = Rbplot.subplots(figsize: [7.0, 3.2])
    ax_bl.title = "KPI Scorecard"
    ax_bl.bullet([
      { label: "MRR", unit: "USD k", actual: 416, target: 390, ranges: [250, 360, 480] },
      { label: "NRR", unit: "%", actual: 118, target: 115, ranges: [95, 110, 130] }
    ])
    assert_valid_svg(f_bl.to_svg)
    assert f_bl.critique.passed?

    # Latency Percentile Fan Chart
    f_fan, ax_fan = Rbplot.subplots(figsize: [7.4, 4.0])
    ax_fan.title = "Latency Fan"
    ax_fan.ylabel = "ms"
    xs = [1, 2, 3, 4, 5, 6]
    ax_fan.fan_chart(xs, p50: [20, 24, 28, 25, 22, 21],
                         p10: [12, 14, 16, 15, 13, 12], p90: [30, 36, 42, 38, 33, 31],
                         p25: [16, 19, 22, 20, 18, 17], p75: [25, 30, 35, 31, 27, 26],
                         p99: [44, 52, 61, 55, 48, 46])
    assert_valid_svg(f_fan.to_svg)
    assert f_fan.critique.passed?

    # ML ROC Curve, PR Curve, Confusion Matrix
    y_true = [1, 1, 1, 1, 0, 1, 0, 0, 0, 0]
    y_score = [0.95, 0.88, 0.81, 0.72, 0.65, 0.61, 0.42, 0.31, 0.18, 0.05]
    f_ml, (ax_r, ax_p, ax_c) = Rbplot.subplots(1, 3, figsize: [12.0, 4.0])
    ax_r.title = "ROC"
    ax_r.roc_curve(y_true, y_score, label: "Model")
    ax_p.title = "PR"
    ax_p.pr_curve(y_true, y_score, label: "Model")
    ax_c.title = "CM"
    ax_c.confusion_matrix([[45, 5], [4, 46]], labels: %w[Neg Pos], normalize: true)
    svg_ml = f_ml.to_svg
    assert_valid_svg(svg_ml)
    assert_includes svg_ml, "AUC ="
    assert_includes svg_ml, "AP ="
    assert_includes svg_ml, "Accuracy: 91.0%"

    # FacetGrid / Small Multiples
    rows = %w[US EU APAC].flat_map do |reg|
      (1..4).map { |m| { region: reg, month: m, mrr: 50 + m * 15 } }
    end
    f_fac = Rbplot.facet(rows, col: :region, kind: :line, x: :month, y: :mrr, title: "MRR by Region")
    assert_equal 3, f_fac.axes.length
    assert_valid_svg(f_fac.to_svg)
  end

  # --- 5. Surgical `fig.patch`, `highlight_series`, Auto-Storytelling & 15-Check Critique ---

  def test_surgical_patch_highlight_and_auto_storytelling_cusum
    fig, ax = Rbplot.subplots(1, 1, width: 760, height: 420)
    ax.title = "Daily Signups"
    ax.ylabel = "Users"
    ax.plot((1..14).to_a, [40, 42, 41, 43, 42, 44, 68, 70, 72, 71, 125, 74, 76, 78], label: "Enterprise")
    ax.plot((1..14).to_a, [20, 21, 22, 22, 23, 24, 24, 25, 25, 26, 26, 27, 27, 28], label: "Starter")

    res = fig.patch([
      { op: :set_theme, theme: :dark },
      { op: :highlight_series, label: "Enterprise", color: "#2dd4bf", mute_others: true },
      { op: :add_hline, y: 75, label: "Goal" },
      { op: :annotate_insights, max_per_axes: 2 }
    ])

    assert_equal :dark, fig.theme.name
    assert_equal "#2dd4bf", ax.series[0].color
    assert_in_delta 0.35, ax.series[1].alpha, 1e-6
    assert_operator ax.annotations.length, :>=, 1
    assert_operator res[:applied].length, :==, 4
    assert_valid_svg(fig.to_svg)

    # New 15-check Critique catches pie micro-slivers and unlabeled twinx
    f_bad, ax_bad = Rbplot.subplots
    ax_bad.title = "Too Many Pie Slices"
    ax_bad.pie({ "A" => 50, "B" => 30, "C" => 10, "D" => 5, "E" => 2, "F" => 2, "G" => 1 })
    assert f_bad.critique.warnings.any? { |w| w.code == :pie_micro_slivers }

    f_twin, ax_t = Rbplot.subplots
    ax_t.title = "Unlabeled Dual Axis"
    ax_t.plot([1, 2, 3], [10, 20, 30], label: "Left")
    ax_t.twinx.plot([1, 2, 3], [100, 200, 300], label: "Right")
    assert f_twin.critique.warnings.any? { |w| w.code == :dual_axis_ambiguity }
  end

  # --- 6. Stateful MCP Server (`figure_id` -> `rbplot_refine` -> `rbplot_diff`) ---

  def test_stateful_mcp_session_render_refine_and_diff
    requests = [
      { "jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => { "protocolVersion" => "2024-11-05" } },
      { "jsonrpc" => "2.0", "id" => 2, "method" => "tools/list" },
      {
        "jsonrpc" => "2.0", "id" => 3, "method" => "tools/call",
        "params" => {
          "name" => "rbplot_render",
          "arguments" => {
            "format" => "svg",
            "spec" => {
              "title" => "Cloud Spend",
              "series" => [{ "type" => "treemap", "values" => { "Compute" => 400, "DB" => 250, "CDN" => 120 } }]
            }
          }
        }
      },
      {
        "jsonrpc" => "2.0", "id" => 4, "method" => "tools/call",
        "params" => {
          "name" => "rbplot_refine",
          "arguments" => {
            "figure_id" => "fig_1",
            "format" => "png",
            "scale" => 2,
            "ops" => [
              { "op" => "set_theme", "theme" => "dark" },
              { "op" => "set_title", "title" => "Cloud Spend (Dark Mode)" }
            ]
          }
        }
      },
      {
        "jsonrpc" => "2.0", "id" => 5, "method" => "tools/call",
        "params" => {
          "name" => "rbplot_diff",
          "arguments" => { "figure_a" => "fig_1", "figure_b" => "fig_1" }
        }
      }
    ]

    input = StringIO.new(requests.map { |r| JSON.generate(r) }.join("\n") + "\n")
    output = StringIO.new
    Rbplot.mcp_server(input: input, output: output).run
    responses = output.string.lines.map { |l| JSON.parse(l) }

    assert_equal 11, responses[1]["result"]["tools"].length

    render_data = JSON.parse(responses[2]["result"]["content"].first["text"])
    assert_equal "fig_1", render_data["figure_id"]

    refine_content = responses[3]["result"]["content"]
    assert_equal false, responses[3]["result"]["isError"]
    img = refine_content.find { |c| c["type"] == "image" }
    assert img, "Expected 2x Retina PNG image block from rbplot_refine"
    refine_data = JSON.parse(refine_content.find { |c| c["type"] == "text" }["text"])
    assert_equal "fig_1", refine_data["figure_id"]
    assert_equal 2.0, refine_data["scale"]
    refute_empty refine_data["structural_changes"]

    diff_data = JSON.parse(responses[4]["result"]["content"].first["text"])
    assert diff_data["identical"]
  end

  # --- 7. New Rails v2 Helpers ---

  def test_rails_v2_helpers
    view = Object.new.extend(Rbplot::Rails::Helpers)
    assert_includes view.rbplot_sankey_chart([["A", "B", 10]], title: "Flow"), "<svg"
    assert_includes view.rbplot_treemap_chart({ "X" => 50, "Y" => 30 }), "<svg"
    assert_includes view.rbplot_cohort_heatmap({ "Jan" => [100, 80, 65] }), "<svg"
    assert_includes view.rbplot_bullet_chart([{ label: "ARR", actual: 90, target: 100, ranges: [50, 80, 120] }]), "<svg"
    assert_includes view.rbplot_fan_chart([1, 2, 3], p50: [10, 12, 11], p10: [5, 6, 5], p90: [18, 20, 19]), "<svg"
    assert_includes view.rbplot_confusion_matrix([[10, 2], [1, 12]]), "<svg"
    assert_includes view.rbplot_roc_curve([1, 1, 0, 0], [0.9, 0.7, 0.4, 0.1]), "<svg"

    fig = Rbplot.auto({ "A" => 10, "B" => 20 }, title: "KPI")
    stream_html = view.rbplot_stream_chart("kpi-stream", fig, channel: "MetricsChannel")
    assert_includes stream_html, 'data-rbplot-channel="MetricsChannel"'
    email_img = view.rbplot_email_image_tag(fig)
    assert_includes email_img, "data:image/png;base64,"
    assert_includes email_img, "KPI"
  end
end
