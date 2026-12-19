# frozen_string_literal: true

require "json"
require "stringio"
require "tmpdir"
require "open3"
require_relative "test_helper"

class TestCritiqueAndSpec < Minitest::Test
  # --- 1. OKLab Perceptual Distance & Color Vision Deficiency Simulation ---

  def test_oklab_delta_e_and_cvd_simulation
    assert_in_delta 0.0, Rbplot::Color.delta_e("#0f766e", "#0f766e"), 1e-6
    assert_operator Rbplot::Color.delta_e("#000000", "#ffffff"), :>, 0.95

    sim_deut = Rbplot::Color.simulate_cvd("#ff0000", :deuteranopia)
    sim_prot = Rbplot::Color.simulate_cvd("#00aa00", :protanopia)
    sim_trit = Rbplot::Color.simulate_cvd("#0000ff", :tritanopia)
    assert_match(/\A#[0-9a-f]{6}\z/, sim_deut)
    assert_match(/\A#[0-9a-f]{6}\z/, sim_prot)
    assert_match(/\A#[0-9a-f]{6}\z/, sim_trit)

    # Pure red and similar-luminance olive green collapse under deuteranopia
    assert_equal false, Rbplot::Color.cvd_safe_palette?(["#b83a2d", "#5e7a2b"], min_delta_e: 0.05)
    # Okabe-Ito top 4 is explicitly colorblind-safe
    assert Rbplot::Color.cvd_safe_palette?(Rbplot::Color::OKABE_ITO.first(4), min_delta_e: 0.05)
  end

  # --- 2. Vector SceneGraph Backend ---

  def test_scene_graph_backend_captures_geometry_and_text_aabbs
    fig, ax = Rbplot.subplots(1, 1, width: 720, height: 440, theme: :impeccable)
    ax.title = "Quarterly ARR"
    ax.ylabel = "USD"
    ax.plot(%w[Q1 Q2 Q3 Q4], [120, 145, 178, 210], label: "ARR")

    sg = fig.scene_graph
    assert_equal "rbplot.scene_graph.v1", sg[:schema]
    assert_equal 720.0, sg[:canvas][:width]
    assert_equal 440.0, sg[:canvas][:height]
    assert_equal 1, sg[:plot_areas].length
    assert sg[:texts].any? { |t| t[:plain_text] == "Quarterly ARR" }
    assert sg[:elements].any? { |e| e[:kind] == :polyline }

    Dir.mktmpdir do |dir|
      path = File.join(dir, "scene.json")
      fig.save(path)
      parsed = JSON.parse(File.read(path))
      assert_equal "rbplot.scene_graph.v1", parsed["schema"]
    end
  end

  # --- 3. Zero-Vision-Token Critique & Deterministic Auto-Fix ---

  def test_critique_passes_clean_impeccable_chart
    fig, ax = Rbplot.subplots(1, 1, width: 760, height: 450, theme: :impeccable)
    ax.title = "Revenue Growth"
    ax.xlabel = "Month"
    ax.ylabel = "MRR"
    ax.yformatter = :currency
    ax.area(%w[Jan Feb Mar Apr May Jun], [40_000, 48_000, 56_000, 64_000, 75_000, 89_000], label: "MRR")

    report = fig.critique
    assert report.passed?, "Expected clean chart to pass critique, got: #{report.to_markdown}"
    assert_operator report.score, :>=, 90
    assert_includes %w[A+ A], report.grade
    assert_includes report.to_markdown, "PASS"
  end

  def test_critique_detects_and_auto_fixes_bar_truncated_baseline_and_overplotting
    fig, ax = Rbplot.subplots(1, 1, width: 720, height: 440)
    ax.title = "Misleading Bar Baseline"
    ax.ylabel = "Score"
    ax.bar(%w[Alpha Beta Gamma], [92, 95, 98])
    ax.set_ylim(90, 100) # Truncates zero!

    before = fig.critique
    assert_equal false, before.passed?
    assert before.errors.any? { |i| i.code == :bar_truncated_baseline }

    res = fig.auto_fix!
    assert res[:improved]
    assert_equal 0.0, ax.ylim[0]
    assert res[:after].passed?, "Expected auto_fix! to resolve bar baseline error: #{res[:after].to_markdown}"
    assert_operator res[:applied_fixes].length, :>=, 1

    # Overplotted scatter + unthinned dense line + CVD-unsafe palette
    fig2, ax2 = Rbplot.subplots(1, 1, width: 720, height: 440)
    ax2.title = "Dense Series Audit"
    ax2.ylabel = "Value"
    n_sc = 1800
    ax2.scatter((0...n_sc).to_a, (0...n_sc).map { |i| Math.sin(i * 0.05) }, alpha: 0.9, label: "Cloud", color: "#b83a2d")
    n_ln = 6000
    ax2.plot((0...n_ln).to_a, (0...n_ln).map { |i| Math.cos(i * 0.01) }, downsample: false, label: "Signal", color: "#5e7a2b")

    rep2 = fig2.critique
    codes = rep2.issues.map(&:code)
    assert_includes codes, :overplotting_scatter
    assert_includes codes, :unthinned_dense_line
    assert_includes codes, :colorblind_separability

    fix2 = fig2.auto_fix!
    assert_in_delta 0.35, ax2.series[0].alpha, 1e-6
    assert_equal :lttb, ax2.series[1].downsample
    assert_operator fix2[:after].score, :>, fix2[:before].score
  end

  def test_critique_catches_empty_figure
    fig = Rbplot.figure(width: 600, height: 400)
    rep = fig.critique
    assert_equal false, rep.passed?
    assert rep.errors.any? { |i| i.code == :empty_figure }
  end

  # --- 4. Declarative Chart Spec v1, JSON Schema & Self-Healing Diagnostics ---

  def test_from_spec_single_and_multi_panel_and_round_trip
    spec = {
      theme: "dark",
      width: 820,
      height: 460,
      title: "SaaS Revenue & Funnel",
      ncols: 2,
      nrows: 1,
      auto_fix: true,
      axes: [
        {
          row: 0, col: 0,
          title: "Monthly MRR",
          ylabel: "USD",
          yformatter: "currency",
          series: [
            {
              type: "area",
              x: %w[2026-01-01 2026-02-01 2026-03-01 2026-04-01],
              y: [40_000, 52_000, 61_500, 78_000],
              smooth: true,
              label: "MRR"
            }
          ],
          hlines: [{ y: 60_000, label: "Target" }]
        },
        {
          row: 0, col: 1,
          title: "Acquisition Funnel",
          series: [
            {
              type: "funnel",
              values: { "Visits" => 25_000, "Signups" => 5_000, "Activated" => 2_100, "Paid" => 680 }
            }
          ]
        }
      ]
    }

    fig = Rbplot.from_spec(JSON.generate(spec))
    assert_equal 2, fig.axes.length
    assert_valid_svg(fig.to_svg)
    assert fig.critique.passed?

    exported = fig.to_spec
    assert_equal "rbplot.spec.v1", exported[:schema]
    assert_equal "dark", exported[:theme]
    assert_equal 2, exported[:axes].length

    schema = Rbplot.spec_schema
    assert_equal "https://json-schema.org/draft/2020-12/schema", schema["$schema"]
    assert_includes schema["properties"]["theme"]["enum"], "impeccable"
  end

  def test_spec_validation_self_healing_did_you_mean_errors
    err = assert_raises(Rbplot::SpecError) do
      Rbplot.from_spec({
        theme: "dakr",
        series: [{ type: "bars", cmap: "virdis", values: { "A" => 10 } }]
      })
    end

    assert_operator err.diagnostics.length, :>=, 3
    joined = err.diagnostics.map { |d| "#{d[:path]} #{d[:suggestion]}" }.join("\n")
    assert_includes joined, '"dark"'
    assert_includes joined, '"bar"'
    assert_includes joined, '"viridis"'
  end

  # --- 5. Intent-Driven Smart Auto-Charting (`Rbplot.auto`) ---

  def test_auto_charting_across_all_data_shapes
    # 1) Tabular temporal + currency + hue
    rows = [
      { date: "2026-01-01", mrr_usd: 12_000, tier: "Pro" },
      { date: "2026-02-01", mrr_usd: 16_000, tier: "Pro" },
      { date: "2026-03-01", mrr_usd: 22_000, tier: "Pro" },
      { date: "2026-01-01", mrr_usd: 30_000, tier: "Enterprise" },
      { date: "2026-02-01", mrr_usd: 36_000, tier: "Enterprise" },
      { date: "2026-03-01", mrr_usd: 45_000, tier: "Enterprise" }
    ]
    f_time = Rbplot.auto(rows, hue: :tier)
    assert_equal :currency, f_time.axes.first.yformatter
    assert f_time.axes.first.direct_labels
    refute_empty f_time.auto_rationale
    assert_valid_svg(f_time.to_svg)

    # 2) 1D numeric distribution -> hist + kde + median line
    f_dist = Rbplot.auto([12, 14, 15, 16, 17, 17, 18, 19, 21, 25, 31])
    assert_operator f_dist.axes.first.series.length, :>=, 3
    assert_valid_svg(f_dist.to_svg)

    # 3) 2D numeric matrix -> heatmap
    f_mat = Rbplot.auto([[1, 2, 3], [4, 5, 6], [7, 8, 9]])
    assert_instance_of Rbplot::Artist::HeatmapSeries, f_mat.axes.first.series.first
    assert_valid_svg(f_mat.to_svg)

    # 4) Mixed-sign bridge hash -> waterfall
    f_wf = Rbplot.auto({ "Start" => 100, "New" => 40, "Churn" => -15, "Expansion" => 22 })
    assert_instance_of Rbplot::Artist::WaterfallSeries, f_wf.axes.first.series.first
    assert_valid_svg(f_wf.to_svg)

    # 5) Funnel keywords + monotone decreasing -> funnel
    f_fn = Rbplot.auto({ "Visits" => 10_000, "Signups" => 2_500, "Activated" => 900, "Paid" => 310 })
    assert_instance_of Rbplot::Artist::FunnelSeries, f_fn.axes.first.series.first
    assert_valid_svg(f_fn.to_svg)
  end

  # --- 6. Deterministic Statistical Readback (`fig.describe`) & Auto WCAG `<desc>` ---

  def test_describe_extracts_stats_and_injects_svg_wcag_alt_text
    fig, ax = Rbplot.subplots(1, 1, width: 720, height: 420)
    ax.title = "Weekly Active Users"
    ax.plot([1, 2, 3, 4, 5, 6], [100, 120, 140, 160, 185, 220], label: "WAU")

    desc = fig.describe
    assert_includes desc.alt_text, "Weekly Active Users"
    assert_includes desc.alt_text, "increased by 120.0%"
    s = desc.axes.first[:series].first
    assert_equal "upward", s[:trend]
    assert_in_delta 120.0, s[:pct_change], 0.1
    assert_equal 220.0, s[:peak][:y]

    # Automatic WCAG <desc> injection in SVG without manually setting accessible_desc
    svg = fig.to_svg
    assert_includes svg, "<desc>"
    assert_includes svg, "increased by 120.0%"

    # Scatter Pearson correlation
    f_sc, ax_sc = Rbplot.subplots
    ax_sc.scatter([1, 2, 3, 4, 5], [2, 4, 6, 8, 10], label: "Linear")
    sc_desc = f_sc.describe
    assert_in_delta 1.0, sc_desc.axes.first[:series].first[:pearson_r], 1e-3
  end

  # --- 7. Deterministic Snapshot Diff (Structural + RGBA Pixels) ---

  def test_snapshot_diff_structural_and_pixel
    fig_a, ax_a = Rbplot.subplots(1, 1, width: 320, height: 200)
    ax_a.title = "Snapshot A"
    ax_a.plot([1, 2, 3], [10, 20, 30], label: "S1")

    fig_b, ax_b = Rbplot.subplots(1, 1, width: 320, height: 200)
    ax_b.title = "Snapshot A"
    ax_b.plot([1, 2, 3], [10, 20, 30], label: "S1")

    same = Rbplot.diff(fig_a, fig_b, pixel: true)
    assert same.identical?
    assert same.structural_identical?
    assert_equal 0, same.pixel_diff[:diff_pixels]

    fig_c, ax_c = Rbplot.subplots(1, 1, width: 320, height: 200)
    ax_c.title = "Snapshot C"
    ax_c.plot([1, 2, 3], [10, 40, 25], label: "S1")

    changed = fig_a.diff(fig_c, pixel: true)
    assert_equal false, changed.identical?
    assert changed.changes.any? { |c| c[:kind] == "text_added" }
    assert_operator changed.pixel_diff[:diff_pixels], :>, 0
  end

  # --- 8. Universal Tool Definitions & Zero-Dependency MCP Server ---

  def test_universal_tool_definitions_for_all_agent_frameworks
    mcp = Rbplot.tool_definitions(format: :mcp)
    openai = Rbplot.tool_definitions(format: :openai)
    anthropic = Rbplot.tool_definitions(format: :anthropic)
    gemini = Rbplot.tool_definitions(format: :gemini)

    assert_equal 18, mcp.length
    assert mcp.all? { |t| t.key?("inputSchema") }
    assert openai.all? { |t| t["type"] == "function" && t["function"].key?("parameters") }
    assert anthropic.all? { |t| t.key?("input_schema") }
    assert gemini.all? { |t| t.key?("parameters") }
  end

  def test_mcp_server_end_to_end_stdio_session_with_live_png_and_resources
    requests = [
      { "jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => { "protocolVersion" => "2024-11-05" } },
      { "jsonrpc" => "2.0", "method" => "notifications/initialized" },
      { "jsonrpc" => "2.0", "id" => 2, "method" => "tools/list" },
      {
        "jsonrpc" => "2.0", "id" => 3, "method" => "tools/call",
        "params" => {
          "name" => "rbplot_render",
          "arguments" => {
            "format" => "png",
            "spec" => {
              "title" => "MCP Live PNG",
              "ylabel" => "Throughput",
              "series" => [{ "type" => "bar", "values" => { "v1" => 120, "v2" => 280, "v3" => 410 } }]
            }
          }
        }
      },
      {
        "jsonrpc" => "2.0", "id" => 4, "method" => "tools/call",
        "params" => {
          "name" => "rbplot_critique",
          "arguments" => {
            "auto_fix" => true,
            "spec" => {
              "title" => "Bad Bar",
              "ylim" => [50, 100],
              "series" => [{ "type" => "bar", "values" => { "A" => 60, "B" => 80 } }]
            }
          }
        }
      },
      { "jsonrpc" => "2.0", "id" => 5, "method" => "resources/list" },
      { "jsonrpc" => "2.0", "id" => 6, "method" => "resources/read", "params" => { "uri" => "rbplot://schema.json" } }
    ]

    input = StringIO.new(requests.map { |r| JSON.generate(r) }.join("\n") + "\n")
    output = StringIO.new
    server = Rbplot.mcp_server(input: input, output: output)
    server.run

    responses = output.string.lines.map { |l| JSON.parse(l) }
    assert_equal 6, responses.length # notification yields no response

    assert_equal "rbplot", responses[0]["result"]["serverInfo"]["name"]
    assert_equal 18, responses[1]["result"]["tools"].length

    # Tool 3 returned both an image/png block AND JSON text block with audit + description
    render_content = responses[2]["result"]["content"]
    assert_equal false, responses[2]["result"]["isError"]
    img_block = render_content.find { |c| c["type"] == "image" }
    assert img_block, "Expected MCP image block for PNG render"
    assert_equal "image/png", img_block["mimeType"]
    decoded_png = img_block["data"].unpack1("m0")
    assert_equal "\x89PNG\r\n\x1A\n".b, decoded_png.byteslice(0, 8)

    # Tool 4 auto-fixed truncated bar baseline
    crit_payload = JSON.parse(responses[3]["result"]["content"].first["text"])
    assert crit_payload["improved"]
    assert crit_payload["after"]["passed"]

    # Resources list & schema read (llms.txt, schema.json, ui://rbplot/viewer)
    assert_equal 3, responses[4]["result"]["resources"].length
    schema_txt = responses[5]["result"]["contents"].first["text"]
    assert_includes schema_txt, "rbplot.spec.v1"
  end

  def test_mcp_server_supports_content_length_framing
    req = JSON.generate({ "jsonrpc" => "2.0", "id" => 9, "method" => "ping" })
    framed = "Content-Length: #{req.bytesize}\r\n\r\n#{req}"
    output = StringIO.new
    Rbplot.mcp_server(input: StringIO.new(framed), output: output).run

    assert_includes output.string, "Content-Length:"
    body = output.string.split("\r\n\r\n", 2).last
    parsed = JSON.parse(body)
    assert_equal 9, parsed["id"]
    assert_equal({}, parsed["result"])
  end

  # --- 9. CLI Executable End-to-End Smoke Test ---

  def test_cli_executable_commands
    exe = File.expand_path("../exe/rbplot", __dir__)

    out, status = Open3.capture2(RbConfig.ruby, exe, "version")
    assert status.success?
    assert_includes out, "rbplot #{Rbplot::VERSION}"

    out, status = Open3.capture2(RbConfig.ruby, exe, "schema")
    assert status.success?
    assert_equal "rbplot.spec.v1", JSON.parse(out)["properties"]["schema"]["const"]

    Dir.mktmpdir do |dir|
      csv_path = File.join(dir, "sales.csv")
      File.write(csv_path, "month,revenue_usd\n2026-01-01,10000\n2026-02-01,15000\n2026-03-01,22000\n")
      svg_out = File.join(dir, "sales.svg")

      out, status = Open3.capture2(RbConfig.ruby, exe, "plot", csv_path, "-o", svg_out, "--audit", "--describe")
      assert status.success?, "CLI plot failed: #{out}"
      assert File.exist?(svg_out)
      assert_valid_svg(File.read(svg_out))
      assert_includes out, "PASS"
    end
  end
end
