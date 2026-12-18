# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "tmpdir"

class TestAgentFeatures < Minitest::Test
  def teardown
    Rbplot::Catalog.clear!
  end

  def revenue_fig
    fig, ax = Rbplot.subplots
    months = (1..6).map { |m| Date.new(2025, m, 1) }
    ax.plot(months, [12, 14, 17, 21, 29, 24].map { _1 * 1000 }, label: "Revenue")
    ax.plot(months, [10, 11, 15, 18, 20, 22].map { _1 * 1000 }, label: "Costs")
    fig
  end

  def test_ask_answers_from_data
    fig = revenue_fig
    peak = fig.ask("Which month did revenue peak?")
    assert_equal :max, peak.intent
    assert_equal 29_000.0, peak.value
    assert_equal "May 2025", peak.evidence[:x]
    assert_includes fig.ask("What was revenue in March?").text, "17,000 in Mar 2025"
    change = fig.ask("How much did costs grow from January to June?")
    assert_equal 12_000.0, change.value
    assert_match(/Revenue is highest in total/, fig.ask("Which series is higher overall?").text)
    assert_in_delta 117_000.0 / 6, fig.ask("average revenue").value, 1e-9
    refute fig.ask("What is the meaning of life?").answered?
  end

  def test_ask_on_bars_and_pies
    fig, ax = Rbplot.subplots
    ax.bar(%w[Mon Tue Wed], [120, 165, 98])
    assert_equal "Tue", fig.ask("Which day was busiest? highest").evidence[:x]
    f2, a2 = Rbplot.subplots
    a2.pie({ "Web" => 50, "iOS" => 30 })
    assert_equal "Web", f2.ask("biggest slice").evidence[:x]
  end

  def mcp(requests)
    input = StringIO.new(requests.map { |r| JSON.generate(r.merge(jsonrpc: "2.0")) + "\n" }.join)
    output = StringIO.new
    server = Rbplot::MCP::Server.new(input: input, output: output, err: StringIO.new)
    server.run
    output.string.lines.map { |l| JSON.parse(l) }
  end

  def test_catalog_over_mcp
    Rbplot.register_chart(:signups, description: "Signups per weekday") do |days: 3|
      fig, ax = Rbplot.subplots
      ax.bar(%w[Mon Tue Wed Thu].first(days), [5, 7, 3, 9].first(days))
      fig
    end
    out = mcp([
                { id: 1, method: "resources/list" },
                { id: 2, method: "resources/read", params: { uri: "rbplot://charts/signups" } },
                { id: 3, method: "tools/call", params: { name: "rbplot_app_charts", arguments: {} } },
                { id: 4, method: "tools/call", params: { name: "rbplot_app_chart", arguments: { name: "signups", params: { days: 2 } } } },
                { id: 5, method: "tools/call", params: { name: "rbplot_ask", arguments: { question: "which day was highest?", spec: revenue_fig.to_spec } } }
              ])
    by_id = out.to_h { |m| [m["id"], m] }
    assert(by_id[1]["result"]["resources"].any? { |r| r["uri"] == "rbplot://charts/signups" })
    assert_includes by_id[2]["result"]["contents"][0]["text"], "<svg"
    assert_includes by_id[3]["result"]["content"][0]["text"], "Signups per weekday"
    rendered = JSON.parse(by_id[4]["result"]["content"].last["text"])
    assert_equal 2, rendered["spec"]["series"][0]["x"].length
    assert_includes by_id[5]["result"]["content"][0]["text"], "Revenue peaked"
  end

  def test_audit_cli_github_annotations
    exe = File.expand_path("../exe/rbplot", __dir__)
    fig, ax = Rbplot.subplots
    ax.bar(%w[Q1 Q2], [96, 98])
    ax.set_ylim(95, 99)
    Dir.mktmpdir do |dir|
      bad = File.join(dir, "bad.rbplot.json")
      File.write(bad, JSON.generate(fig.to_spec))
      good_fig, gax = Rbplot.subplots
      gax.bar(%w[Q1 Q2], [96, 98])
      gax.ylabel = "Units"
      good = File.join(dir, "good.rbplot.json")
      File.write(good, JSON.generate(good_fig.to_spec))
      out, status = Open3.capture2(RbConfig.ruby, exe, "audit", "--format", "github", bad, good)
      assert_equal 1, status.exitstatus
      assert_match(/^::error file=.*bad\.rbplot\.json,title=rbplot bar_truncated_baseline::/, out)
      _, status = Open3.capture2(RbConfig.ruby, exe, "audit", "--format", "github", "--fail-on", "never", bad)
      assert_equal 0, status.exitstatus
      _, status = Open3.capture2(RbConfig.ruby, exe, "audit", "--format", "github", good)
      assert_equal 0, status.exitstatus
    end
  end

  def test_action_yml_runs_the_cli
    action = File.read(File.expand_path("../action.yml", __dir__))
    assert_includes action, "audit --format github"
    assert_includes action, "using: composite"
  end
end
