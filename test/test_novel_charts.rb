# frozen_string_literal: true

require_relative "test_helper"
require "date"
require "json"

class TestNovelCharts < Minitest::Test
  NORM = ->(svg) { svg.gsub(/rp\h{8}/, "rp") }

  def round_trip(fig)
    assert_valid_svg fig.to_svg
    back = Rbplot.from_spec(JSON.generate(fig.to_spec))
    assert_equal NORM.call(fig.to_svg), NORM.call(back.to_svg), "spec round trip"
    %i[png pdf].each { |f| refute_empty fig.public_send(:"to_#{f}") }
  end

  def test_vintage_revision_chart
    q = (1..6).map { |i| Date.new(2024, i * 2 - 1, 1) }
    first = [100, 102, 101, 104, 106, 105]
    fig = Rbplot.figure
    res = fig.gca.vintage(q, { "2024-06-30" => first, "2024-09-30" => first.map { |v| v * 1.01 },
                               "2024-12-31" => first.map { |v| v * 1.02 } })
    assert_in_delta 2.0, res[:revision_pct], 1e-9
    assert_match(/Revised up 2.0%/, fig.gca.subtitle)
    assert_includes fig.to_svg, "Latest (Dec 31, 2024)"
    round_trip(fig)
    assert_raises(Rbplot::InvalidDataError) { Rbplot.figure.gca.vintage(q, { "a" => first }) }
    assert_raises(Rbplot::InvalidDataError) { Rbplot.figure.gca.vintage(q, { "a" => first, "b" => [1] }) }
  end

  def test_delta_bars_lines_and_missing
    fig = Rbplot.figure
    changes = fig.gca.delta(%w[a b c d], [10, 20, nil, 40], [12, 15, 30, 40], top: 2)
    assert_equal [{ x: "b", change: -5.0 }, { x: "a", change: 2.0 }], changes
    round_trip(fig)
    line = Rbplot.figure
    line.gca.delta([1, 2, 3, 4], [1, 2, 3, 4], [1, 3, 2, 5])
    round_trip(line)
  end

  def test_rank_probabilities_rows_sum_to_100
    fig = Rbplot.figure
    res = fig.gca.rank_probabilities({ "A" => [80, 3], "B" => [79, 3], "C" => [60, 2] }, draws: 2000)
    assert_equal %w[A B C], res.map { |r| r[:item] }
    hm = fig.gca.series.find { |s| s.is_a?(Rbplot::Artist::HeatmapSeries) }
    hm.matrix.each { |row| assert_in_delta 100.0, row.sum, 0.5 }
    hm.matrix.transpose.each { |col| assert_in_delta 100.0, col.sum, 0.5 }
    assert_operator res.last[:p_top], :<, 0.01
    again = Rbplot.figure.gca.rank_probabilities({ "A" => [80, 3], "B" => [79, 3], "C" => [60, 2] }, draws: 2000)
    assert_equal res, again, "seeded, so deterministic"
    samples = Rbplot.figure.gca.rank_probabilities({ "x" => [1, 2, 3], "y" => [10, 11, 12] }, draws: 500)
    assert_equal "y", samples.first[:item]
    round_trip(fig)
  end

  def test_evidence_bars_from_n_and_sd
    fig = Rbplot.figure
    s = fig.gca.evidence_bar(%w[big small], [5.0, 5.0], n: [10_000, 9], sd: [20, 20])
    width = ->(i) { s.upper[i] - s.lower[i] }
    assert_operator width.call(1), :>, 20 * width.call(0)
    assert_in_delta 2 * 1.96 * 20 / Math.sqrt(10_000), width.call(0), 1e-9
    assert_match(/95% interval/, fig.gca.caption)
    round_trip(fig)
    h = Rbplot.figure
    h.gca.evidence_bar(%w[a b], [3, -2], error: [1, 0.5], horizontal: true)
    round_trip(h)
    assert_raises(Rbplot::InvalidDataError) { Rbplot.figure.gca.evidence_bar(%w[a], [1]) }
  end

  # Property: volume + mix + price always equals the change in revenue.
  def test_driver_bridge_adds_up_for_random_inputs
    rng = Random.new(7)
    30.times do
      segs = %w[A B C D].first(rng.rand(1..4))
      mk = -> { segs.to_h { |s| [s, { units: rng.rand(0..500), price: rng.rand(1.0..80.0).round(2) }] } }
      before = mk.call
      after = mk.call
      after["New"] = { units: rng.rand(1..50), price: 12.0 } if rng.rand < 0.3
      res = Rbplot.figure.gca.driver_bridge(before: before, after: after, detail: rng.rand < 0.5)
      assert_in_delta res[:after] - res[:before], res[:volume] + res[:mix] + res[:price], 1e-6 * [res[:after].abs, 1].max
    end
    fig = Rbplot.figure
    fig.gca.driver_bridge(before: { "A" => { units: 10, price: 5 } }, after: { "A" => { units: 12, price: 6 } })
    round_trip(fig)
  end

  def test_lens_bar_only_when_needed
    fig = Rbplot.figure
    res = fig.gca.lens_bar(%w[a b c d], [1000, 900, 20, 10])
    assert_equal %w[c d], res[:lens]
    assert_equal 1, fig.gca.insets.length
    round_trip(fig)
    plain = Rbplot.figure
    assert_empty plain.gca.lens_bar(%w[a b], [10, 8])[:lens]
    assert_empty plain.gca.insets
  end

  def test_agent_trace
    ev = [{ name: "plan", kind: "model", start: 0, end: 2, tokens: 900 },
          { name: "fetch", kind: "tool", start: 2.1, duration: 1.5, status: "error" },
          { "name" => "answer", "kind" => "model", "start" => 3.7, "end" => 5.0, "tokens" => 300 }]
    fig = Rbplot.figure
    res = fig.gca.agent_trace(ev)
    assert_equal %w[model tool], res[:lanes]
    assert_in_delta 5.0, res[:seconds]
    assert_match(/3 steps in 5.0 s, 1 failed, 1,200 tokens/, fig.gca.subtitle)
    round_trip(fig)
  end

  def test_missing_bar_values_stay_missing
    fig = Rbplot.figure
    s = fig.gca.bar(%w[a b c], [1, nil, 3])
    assert s.values[1].nan?
    assert_equal({ values: 3, drawn: 2, missing: 1, outside_limits: 0 }, fig.verify[:data_accounting].detail)
    assert_equal 2, fig.scene_graph[:elements].count { |e| e[:kind] == :rect && e[:series_id] }
    assert_includes fig.lint(fix: false).diagnostics.map(&:code), :missing_values_hidden
  end

  def test_receipt
    fig = Rbplot.figure
    fig.gca.bar(%w[a b c], [1, nil, 3])
    fig.receipt!(source: "orders")
    cap = fig.caption
    assert_match(/Source: orders · 2 of 3 values drawn · 1 missing · data \h{10} · \d\/\d checks passed/, cap)
    fig.receipt!
    assert_equal 1, fig.caption.scan("checks passed").length, "receipt! replaces its own line"
  end

  def test_diff_chart_between_figures_and_revisions
    a = Rbplot.figure(title: "Orders")
    a.gca.bar(%w[N S E], [10, 20, 30])
    b = Rbplot.figure(title: "Orders")
    b.gca.bar(%w[N S W], [12, 15, 9])
    d = Rbplot.diff_chart(a, b)
    assert_equal "Orders", d.suptitle
    assert_valid_svg d.to_svg
    a.commit("v1")
    a.gca.series.clear
    a.gca.bar(%w[N S E], [11, 25, 30])
    assert_valid_svg a.diff_chart("HEAD").to_svg
  end

  def test_sentence_word_scale_graphics
    html = Rbplot.sentence("Revenue {spark:1,3,2,5} hit {bar:42/50}, {delta:+12%}, {dots:3/5}, NPS {range:-100,40,100} <script>")
    assert_equal 5, html.scan("<svg").length
    assert_includes html, "&lt;script&gt;"
    refute_includes html, "<script>"
    assert_includes html, %(aria-label="42 of 50 (84%)")
    assert_includes html, %(aria-label="3 of 5")
    assert_includes html, %(aria-label="up 12%")
    assert_includes Rbplot.sentence("{delta:-3%}"), "#be123c"
    assert_raises(Rbplot::InvalidDataError) { Rbplot.sentence("{bar:5/0}") }
    assert_raises(Rbplot::InvalidDataError) { Rbplot.sentence("{dots:3/50}") }
    assert_equal %(<span class="rbplot-sentence">no tokens</span>), Rbplot.sentence("no tokens")
  end
end
