# frozen_string_literal: true

require "json"
require "stringio"
require "tmpdir"
require_relative "test_helper"

class TestV3ResearchSota < Minitest::Test
  # --- 1. Natural / Calendar Category Sorting & DuckDB / ActiveRecord Bridges ---

  def test_natural_sort_categories_prevents_alphabetical_calendar_bugs
    assert_equal %w[Mon Tue Wed Thu Fri Sat Sun],
                 Rbplot::Data.natural_sort_categories(%w[Fri Mon Sat Sun Thu Tue Wed])

    assert_equal %w[Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec],
                 Rbplot::Data.natural_sort_categories(%w[Dec Apr Aug Feb Jan Jul Jun Mar May Nov Oct Sep])

    assert_equal ["Q1 2025", "Q2 2025", "Q3 2025", "Q4 2025", "Q1 2026"],
                 Rbplot::Data.natural_sort_categories(["Q4 2025", "Q1 2026", "Q2 2025", "Q1 2025", "Q3 2025"])

    assert_equal %w[Low Medium High Critical],
                 Rbplot::Data.natural_sort_categories(%w[High Critical Low Medium])

    assert_equal ["Step 1", "Step 2", "Step 10"],
                 Rbplot::Data.natural_sort_categories(["Step 10", "Step 1", "Step 2"])
  end

  def test_duckdb_and_activerecord_result_bridges
    # DuckDB::Result duck type (columns -> Struct.new(:name), each -> Array)
    col_struct = Struct.new(:name)
    duck_like = Class.new do
      def initialize(cols, rows)
        @cols = cols
        @rows = rows
      end

      def columns
        @cols
      end

      def each(&block)
        @rows.each(&block)
      end
    end.new([col_struct.new("day"), col_struct.new("sales")], [%w[Fri 120], %w[Mon 90], %w[Wed 150]])

    assert Rbplot::Data.tabular?(duck_like)
    rows = Rbplot::Data.to_rows(duck_like)
    assert_equal 3, rows.length
    assert_equal "Fri", rows.first[:day]

    # ActiveRecord::Result duck type (columns -> Array<String>, rows -> Array<Array>)
    ar_like = Struct.new(:columns, :rows).new(%w[month mrr], [["Mar", 62_000], ["Jan", 40_000], ["Feb", 51_000]])
    assert Rbplot::Data.tabular?(ar_like)
    fig = Rbplot.grammar(ar_like, title: "ActiveRecord Revenue")
                .mark(:bar)
                .encode(x: :month, y: :mrr, sort: :calendar, yformatter: :currency)
                .to_figure
    svg = fig.to_svg
    assert_valid_svg(svg)
    # Jan must appear before Feb, Feb before Mar in calendar order
    assert_operator svg.index(">Jan<"), :<, svg.index(">Feb<")
    assert_operator svg.index(">Feb<"), :<, svg.index(">Mar<")
  end

  # --- 2. Channel-Based Grammar, Strict Unknown-Key Rejection, Resolved Spec ---

  def test_channel_grammar_api_and_declarative_spec_mode
    rows = [
      { day: "Fri", tier: "Pro", rev: 420 },
      { day: "Mon", tier: "Pro", rev: 280 },
      { day: "Wed", tier: "Pro", rev: 350 },
      { day: "Fri", tier: "Enterprise", rev: 910 },
      { day: "Mon", tier: "Enterprise", rev: 640 },
      { day: "Wed", tier: "Enterprise", rev: 780 }
    ]

    fig = Rbplot.from_spec({
      title: "Weekday Revenue by Tier",
      theme: "impeccable",
      data: rows,
      mark: "bar",
      encode: { x: "day", y: "rev", color: "tier", sort: "calendar", aggregate: "sum", yformatter: "currency" }
    })

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_operator svg.index(">Mon<"), :<, svg.index(">Wed<")
    assert_operator svg.index(">Wed<"), :<, svg.index(">Fri<")

    resolved = fig.resolved_spec
    assert_equal "impeccable", resolved[:theme]
    assert_equal "currency", resolved[:axes].first[:yformatter]
    assert_equal "groupedbar", resolved[:axes].first[:series].first[:type]
  end

  def test_strict_unknown_key_rejection_with_did_you_mean
    err = assert_raises(Rbplot::SpecError) do
      Rbplot.from_spec({
        theem: "dark",
        series: [{ type: "line", x: [1, 2, 3], y: [4, 5, 6], smoth: true }]
      })
    end

    joined = err.diagnostics.map { |d| "#{d[:path]} #{d[:suggestion]}" }.join("\n")
    assert_includes joined, "$.theem"
    assert_includes joined, '"theme"'
    assert_includes joined, "$.series[0].smoth"
    assert_includes joined, '"smooth"'
  end

  # --- 3. Calibrated No-Revision Gate (arXiv:2611.38442) ---

  def test_calibrated_no_revision_gate_avoids_mutating_high_scoring_charts
    fig, ax = Rbplot.subplots(1, 1, width: 760, height: 440, theme: :impeccable)
    ax.title = "Healthy MRR"
    ax.xlabel = "Quarter"
    ax.ylabel = "USD"
    ax.yformatter = :currency
    ax.plot(%w[Q1 Q2 Q3 Q4], [40_000, 52_000, 68_000, 84_000], label: "MRR")

    rep = fig.critique
    assert_equal false, rep.should_revise?
    assert_equal :none, rep.revision_scope

    res = fig.auto_fix!
    assert_equal true, res[:skipped_by_gate]
    assert_empty res[:applied_fixes]
  end

  # --- 4. ggrepel 2D Force-Directed Label Repulsion ---

  def test_ggrepel_2d_label_repulsion_eliminates_collisions_on_crowded_scatter
    fig, ax = Rbplot.subplots(1, 1, width: 760, height: 440, theme: :impeccable)
    ax.title = "Engine Latency vs Throughput"
    ax.xlabel = "Throughput (req/s)"
    ax.ylabel = "p99 Latency (ms)"

    xs = [12, 13, 14, 15, 16, 17, 25, 26, 27, 28, 42, 43, 44, 55, 56, 58]
    ys = [48, 50, 49, 52, 51, 53, 30, 31, 32, 29, 22, 23, 21, 15, 16, 14]
    names = %w[Alpha Beta Gamma Delta Epsilon Zeta Eta Theta Iota Kappa Lambda Mu Nu Xi Omicron Pi]

    ax.scatter(xs, ys, point_labels: names, repel: true)

    svg = fig.to_svg
    assert_valid_svg(svg)
    names.each { |n| assert_includes svg, ">#{n}<" }

    rep = fig.critique
    assert rep.passed?, "Expected repelled scatter to pass critique cleanly: #{rep.to_markdown}"
    assert_equal 0, rep.issues.count { |i| i.code == :text_collision }
  end

  # --- 5. Chartability / Data Navigator Keyboard Nav + Accessible Table View ---

  def test_html_backend_v3_keyboard_nav_aria_live_and_table_toggle
    fig, ax = Rbplot.subplots(1, 1, width: 720, height: 400, theme: :impeccable)
    ax.title = "Accessible Weekly Signups"
    ax.plot(%w[Mon Tue Wed Thu Fri], [120, 145, 162, 158, 210], label: "Signups")

    html = fig.to_interactive_html.to_s
    assert_includes html, 'tabindex="0"'
    assert_includes html, 'aria-live="polite"'
    assert_includes html, "rp-table-btn"
    assert_includes html, "ArrowRight"
    assert_includes html, "ArrowDown"
    assert_includes html, "toggleTable"
  end

  # --- 6. Mosaic-Style Cross-Filtering Dashboard & RubyLLM Integration ---

  def test_cross_filtering_dashboard_and_rails_helper
    rows = [
      { month: "Jan", region: "NA", tier: "Enterprise", seats: 120, mrr: 48_000 },
      { month: "Feb", region: "NA", tier: "Enterprise", seats: 145, mrr: 56_000 },
      { month: "Jan", region: "EU", tier: "Pro", seats: 40, mrr: 14_000 },
      { month: "Feb", region: "EU", tier: "Pro", seats: 55, mrr: 19_500 }
    ]

    dash = Rbplot.dashboard(rows, title: "Revenue Command Center", theme: :adaptive) do |d|
      d.filter(:tier)
      d.kpi("Total MRR", :mrr, agg: :sum, format: :currency)
      d.bar(x: :region, y: :mrr, title: "MRR by Region", format: :currency)
      d.line(x: :month, y: :mrr, title: "Monthly MRR", format: :currency)
      d.scatter(x: :seats, y: :mrr, color: :tier, title: "Seats vs MRR")
      d.table(columns: %i[month region tier seats mrr], limit: 5)
    end

    html = dash.to_html.to_s
    assert_includes html, "Revenue Command Center"
    assert_includes html, "rpd-chip"
    assert_includes html, "rbplot:filter"
    assert_includes html, "prefers-color-scheme:dark"

    view = Object.new.extend(Rbplot::Rails::Helpers)
    helper_html = view.rbplot_dashboard(rows, title: "Rails Dash") { |d| d.bar(x: :region, y: :mrr) }
    assert_includes helper_html.to_s, "Rails Dash"
  end

  def test_ruby_llm_tools_bridge_executes_without_ruby_llm_gem
    tools = Rbplot.ruby_llm_tools(only: %w[rbplot_auto_plot rbplot_refine])
    assert_equal 2, tools.length
    assert_equal "rbplot_auto_plot", tools.first.name

    res = tools.first.execute(data: { "Mon" => 10, "Tue" => 25, "Wed" => 18 }, title: "RubyLLM Plot")
    assert res[:ok]
    fid = res[:data][:figure_id]
    refute_nil fid
    assert res[:data][:resolved_spec]

    ref_res = tools.last.execute(figure_id: fid, ops: [{ op: "set_theme", theme: "dark" }], format: "svg")
    assert ref_res[:ok]
    assert_equal "dark", ref_res[:data][:resolved_spec][:theme]
  end

  # --- 7. Official MCP Apps Extension (SEP-1865) + MCP 2026-07-28 server/discover ---

  def test_mcp_apps_sep_1865_and_server_discover
    requests = [
      { "jsonrpc" => "2.0", "id" => 1, "method" => "server/discover" },
      { "jsonrpc" => "2.0", "id" => 2, "method" => "tools/list" },
      { "jsonrpc" => "2.0", "id" => 3, "method" => "resources/list" },
      { "jsonrpc" => "2.0", "id" => 4, "method" => "resources/read", "params" => { "uri" => "ui://rbplot/viewer" } },
      {
        "jsonrpc" => "2.0", "id" => 5, "method" => "tools/call",
        "params" => {
          "name" => "rbplot_render",
          "arguments" => {
            "format" => "png",
            "spec" => {
              "title" => "MCP App Chart",
              "data" => [{ "day" => "Fri", "v" => 40 }, { "day" => "Mon", "v" => 20 }, { "day" => "Wed", "v" => 35 }],
              "mark" => "bar",
              "encode" => { "x" => "day", "y" => "v", "sort" => "calendar" }
            }
          }
        }
      }
    ]

    input = StringIO.new(requests.map { |r| JSON.generate(r) }.join("\n") + "\n")
    output = StringIO.new
    Rbplot.mcp_server(input: input, output: output).run
    responses = output.string.lines.map { |l| JSON.parse(l) }

    # 1. MCP 2026-07-28 server/discover
    disc = responses[0]["result"]
    assert_includes disc["protocolVersions"], "2026-07-28"
    assert_equal "2026-01-26", disc["capabilities"]["extensions"]["io.modelcontextprotocol/ui"]["version"]

    # 2. Tool definitions carry SEP-1865 _meta.ui.resourceUri
    render_tool = responses[1]["result"]["tools"].find { |t| t["name"] == "rbplot_render" }
    assert_equal "ui://rbplot/viewer", render_tool["_meta"]["ui"]["resourceUri"]
    assert_equal "ui://rbplot/viewer", render_tool["_meta"]["ui/resourceUri"]

    # 3. Resource list exposes ui://rbplot/viewer with official mcp-app MIME type
    ui_res = responses[2]["result"]["resources"].find { |r| r["uri"] == "ui://rbplot/viewer" }
    refute_nil ui_res
    assert_equal "text/html;profile=mcp-app", ui_res["mimeType"]

    # 4. Reading ui://rbplot/viewer returns interactive MCP App HTML speaking ui/initialize & tools/call
    ui_doc = responses[3]["result"]["contents"].first
    assert_equal "text/html;profile=mcp-app", ui_doc["mimeType"]
    assert_includes ui_doc["text"], "ui/initialize"
    assert_includes ui_doc["text"], "ui/notifications/tool-result"
    assert_includes ui_doc["text"], "rbplot_refine"

    # 5. Visual tool returns BOTH PNG image content AND structuredContent with live SVG + resolved_spec
    call_res = responses[4]["result"]
    assert_equal false, call_res["isError"]
    assert call_res["content"].any? { |c| c["type"] == "image" && c["mimeType"] == "image/png" }
    sc = call_res["structuredContent"]
    refute_nil sc
    assert_includes sc["svg"], "<svg"
    assert_equal "fig_1", sc["figure_id"]
    assert sc["resolved_spec"]
  end
end
