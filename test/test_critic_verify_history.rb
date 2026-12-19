# frozen_string_literal: true

require_relative "test_helper"
require "date"
require "json"
require_relative "../examples/cookbook/recipes"

class TestCritic < Minitest::Test
  def bars(values = [120, 135, 128, 140], labels: %w[North South East West])
    fig = Rbplot.figure
    fig.gca.bar(labels, values)
    fig
  end

  def codes(input) = Rbplot::Critic.analyze(input, fix: false).diagnostics.map(&:code)

  def test_layers_and_corrected_copy_for_truncated_bars
    fig = bars
    fig.gca.ylim = [100, 150]
    report = Rbplot::Critic.analyze(fig)
    assert_includes report.diagnostics.map(&:code), :bar_truncated_baseline
    assert_equal :perceptual, report.diagnostics.find { |d| d.code == :bar_truncated_baseline }.layer
    refute report.passed?
    assert_equal :passed, report.corrected_figure.verify[:bar_lengths_proportional].status
    assert_equal [100, 150], fig.gca.ylim, "the original stays untouched"
    assert_kind_of Hash, report.corrected_spec
    assert_match(/Chart review/, report.to_markdown)
    assert_equal report.score, JSON.parse(report.to_json)["score"]
  end

  def test_accepts_spec_json_and_vega_lite
    spec = JSON.generate(bars.to_spec)
    assert_equal :spec, Rbplot::Critic.analyze(spec).source_format
    vl = { "$schema" => "https://vega.github.io/schema/vega-lite/v5.json",
           "data" => { "values" => [{ "a" => "x", "b" => 120 }, { "a" => "y", "b" => 130 }] },
           "mark" => "bar",
           "encoding" => { "x" => { "field" => "a", "type" => "nominal" },
                           "y" => { "field" => "b", "type" => "quantitative", "scale" => { "domain" => [100, 140] } } } }
    report = Rbplot::Critic.analyze(vl)
    assert_equal :vega_lite, report.source_format
    assert_includes report.diagnostics.map(&:code), :bar_truncated_baseline
    assert_equal [0.0, 140.0], report.corrected_vega_lite["encoding"]["y"]["scale"]["domain"]
    assert_raises(ArgumentError) { Rbplot::Critic.analyze(42) }
  end

  def test_data_integrity_missing_and_hidden
    fig = Rbplot.figure
    ax = fig.gca
    ax.plot([1, 2, 3, 4, 5, 6], [1, nil, 3, Float::NAN, 5, 6], label: "a")
    ax.ylim = [0, 4]
    c = codes(fig)
    assert_includes c, :missing_values_hidden
    assert_includes c, :points_outside_limits
  end

  def test_temporal_gaps_and_incomplete_last_period
    days = (0...10).map { |i| Date.new(2024, 1, 1) + i } + [Date.new(2024, 3, 1), Date.new(2024, 3, 2)]
    fig = Rbplot.figure
    fig.gca.plot(days, Array.new(12) { |i| 10 + i })
    assert_includes codes(fig), :irregular_time_gaps

    today = Date.today
    months = (0...6).map { |i| today << (5 - i) }.map { |d| Date.new(d.year, d.month, 1) }
    fig = Rbplot.figure
    fig.gca.plot(months, [100, 104, 98, 103, 101, 30], label: "orders")
    assert_includes codes(fig), :incomplete_last_period
  end

  def test_statistical_and_semantic_checks
    fig = bars
    fig.gca.ylabel = "Average order value"
    assert_includes codes(fig), :missing_uncertainty

    fig = Rbplot.figure
    fig.gca.hist(Array.new(500) { |i| Math.sin(i) }, bins: 3)
    assert_includes codes(fig), :histogram_bins

    fig = Rbplot.figure
    fig.gca.plot([1, 2, 3], [1, 2, 3], label: "Revenue ($)")
    fig.gca.plot([1, 2, 3], [2, 3, 4], label: "Revenue (₹)")
    assert_includes codes(fig), :mixed_units

    fig = Rbplot.figure
    fig.gca.plot([1, 2, 3], [0.2, 0.3, 0.25], label: "conversion")
    fig.gca.plot([1, 2, 3], [1200, 1500, 1400], label: "visits")
    assert_includes codes(fig), :share_and_count_mixed
  end

  def test_privacy_detects_and_redacts_without_false_positives
    fig = bars([1, 2, 3], labels: ["jane@example.com", "4111 1111 1111 1111", "ABCDE1234F"])
    fig.gca.title = "Calls from +91 98765 43210 on 2024-01-15, total 1,234,567"
    report = Rbplot::Critic.analyze(fig)
    kinds = report.diagnostics.select { |d| d.code == :personal_data_in_labels }.map { |d| d.details[:kind] }
    assert_includes kinds, :email
    assert_includes kinds, :card_number
    assert_includes kinds, :india_pan
    assert_includes kinds, :phone
    corrected_text = JSON.generate(report.corrected_spec)
    refute_includes corrected_text, "jane@example.com"
    refute_includes corrected_text, "4111 1111 1111 1111"
    assert_includes corrected_text, "2024-01-15", "dates are not phone numbers"
    assert_includes corrected_text, "1,234,567", "plain totals are not card numbers"

    clean = bars
    clean.gca.title = "Orders in 2024: 1,234,567 (+12%)"
    refute_includes codes(clean), :personal_data_in_labels
    assert_equal 2, Rbplot.figure.tap { |f| f.gca.bar(%w[a b], [1, 2]); f.gca.title = "x@y.io and z@w.io" }.redact!
  end

  def test_clean_chart_has_no_data_layer_findings
    fig = bars
    fig.gca.title = "Revenue by region"
    fig.gca.ylabel = "Revenue"
    layers = Rbplot::Critic.analyze(fig).diagnostics.map(&:layer)
    assert_empty layers & %i[data_integrity temporal semantic privacy]
  end
end

class TestVerify < Minitest::Test
  def test_clean_chart_passes_every_checked_property
    fig = Rbplot.figure
    fig.gca.bar(%w[a b c], [3, 5, 4])
    m = fig.verify
    assert m.passed?
    assert_equal :passed, m[:bar_lengths_proportional].status
    assert_equal :exhaustive, m[:bar_lengths_proportional].method
    assert_equal :heuristic, m[:readability].method
    assert_equal :passed, m[:geometry_within_canvas].status
    assert_match(/\Asha256:\h{64}\z/, m.fingerprint)
    h = JSON.parse(m.to_json)
    assert_equal "rbplot-verification/1", h["format"]
  end

  def test_truncated_bars_fail_proportionality
    fig = Rbplot.figure
    fig.gca.bar(%w[a b c], [120, 135, 128])
    fig.gca.ylim = [100, 140]
    assert_equal :failed, fig.verify[:bar_lengths_proportional].status
    assert_includes fig.verify.failures, :bar_lengths_proportional
  end

  def test_horizontal_bars_and_stacks
    fig = Rbplot.figure
    fig.gca.barh(%w[a b c], [3, 5, 4])
    assert_equal :passed, fig.verify[:bar_lengths_proportional].status
    fig = Rbplot.figure
    fig.gca.stacked_bar({ "x" => [1, 2], "y" => [3, 4] }, categories: %w[p q])
    assert_equal :passed, fig.verify[:stack_totals_preserved].status
  end

  def test_data_accounting_counts_missing_and_hidden
    fig = Rbplot.figure
    fig.gca.scatter([1, 2, 3, 4], [1, nil, 3, 40])
    fig.gca.ylim = [0, 10]
    d = fig.verify[:data_accounting]
    assert_equal :warning, d.status
    assert_equal({ values: 4, drawn: 2, missing: 1, outside_limits: 1 }, d.detail)
  end

  def test_scale_monotonic_on_log_and_dates
    fig = Rbplot.figure
    fig.gca.plot([1, 10, 100, 1000], [1, 2, 3, 4])
    fig.gca.set_xscale(:log)
    assert_equal :passed, fig.verify[:scale_monotonicity].status
    fig = Rbplot.figure
    fig.gca.plot([Date.new(2024, 1, 1), Date.new(2024, 2, 1), Date.new(2024, 3, 1)], [1, 3, 2])
    assert_equal :passed, fig.verify[:scale_monotonicity].status
  end

  def test_minmax_downsampling_keeps_extrema
    xs = (0...6000).map(&:to_f)
    ys = xs.map { |x| Math.sin(x / 50.0) + (x == 3001 ? 9 : 0) }
    fig = Rbplot.figure
    fig.gca.plot(xs, ys, downsample: :minmax)
    assert_equal :passed, fig.verify[:downsampling_keeps_extrema].status
  end

  def test_manifest_embeds_in_svg
    fig = Rbplot.figure
    fig.gca.bar(%w[a b], [1, 2])
    svg = fig.to_svg(manifest: true)
    assert_valid_svg svg
    json = svg[%r{<metadata id="rbplot-verification"><!\[CDATA\[(.*?)\]\]></metadata>}m, 1]
    assert_equal "rbplot-verification/1", JSON.parse(json)["format"]
    refute_includes fig.to_svg, "rbplot-verification"
  end
end

class TestRecommend < Minitest::Test
  ROWS = %w[North South East West Central].each_with_index.flat_map do |r, i|
    (1..8).map { |q| { "region" => r, "quarter" => "#{2023 + (q - 1) / 4}-Q#{(q - 1) % 4 + 1}", "revenue" => 100 + i * 20 + q * (3 + i) } }
  end

  def test_compare_growth_prefers_lines_and_explains_rejections
    rec = Rbplot.recommend(ROWS, intent: :compare_growth, measure: :revenue, dimension: :region, time: :quarter)
    assert_equal :multi_line, rec.best.chart
    assert_includes rec.candidates.map(&:chart), :small_multiples
    assert(rec.rejected.any? { |r| r[:chart] == :dumbbell && r[:reason].include?("exactly two") })
    assert_operator rec.best.reasons.length, :>=, 2
    assert_kind_of Rbplot::Figure, rec.figure
    sm = rec.candidates.index { |c| c.chart == :small_multiples }
    assert_equal 5, rec.figure(sm).axes.length
    assert_match(/Multi-series line/, rec.to_markdown)
  end

  def test_auto_intents
    assert_equal :compare, Rbplot.recommend({ "a" => 3, "b" => 5, "c" => 2 }).intent
    assert_equal :distribution, Rbplot.recommend(Array.new(100) { |i| Math.sin(i) }).intent
    assert_equal :histogram, Rbplot.recommend(Array.new(100) { |i| Math.sin(i) }).best.chart
    pts = Array.new(50) { |i| { "height" => 150 + i, "weight" => 50 + i * 0.7 } }
    assert_equal :scatter, Rbplot.recommend(pts).best.chart
  end

  def test_rank_many_categories_and_pie_rules
    many = (1..20).to_h { |i| ["Category #{i}", i * 3] }
    rec = Rbplot.recommend(many, intent: :rank)
    assert_equal :barh_sorted, rec.best.chart
    assert(rec.rejected.any? { |r| r[:chart] == :pie })
    neg = Rbplot.recommend({ "a" => 3, "b" => -2, "c" => 1 }, intent: :composition)
    assert(neg.rejected.any? { |r| r[:chart] == :pie && r[:reason].include?("negative") })
  end

  def test_two_periods_get_dumbbell
    rows = %w[A B C D].flat_map { |g| [{ "g" => g, "year" => 2023, "v" => 10 }, { "g" => g, "year" => 2024, "v" => 14 }] }
    rec = Rbplot.recommend(rows, intent: :change, measure: :v, dimension: :g, time: :year)
    assert_equal :dumbbell, rec.best.chart
    assert_kind_of Rbplot::Figure, rec.figure
  end

  def test_explore_and_errors
    fig = Rbplot.explore(ROWS, intent: :compare, measure: :revenue, dimension: :region)
    assert_operator fig.axes.length, :>=, 2
    assert_valid_svg fig.to_svg
    assert_raises(ArgumentError) { Rbplot.recommend(ROWS, intent: :vibes) }
    assert_raises(ArgumentError) { Rbplot.recommend(ROWS, measure: :nope) }
    assert_raises(ArgumentError) { Rbplot.recommend([]) }
  end
end

class TestHistory < Minitest::Test
  def chart
    fig = Rbplot.figure
    fig.gca.plot([1, 2, 3, 4], [3, 1, 4, 1], label: "a")
    fig.gca.title = "First"
    fig
  end

  def test_commit_log_undo_redo_checkout
    fig = chart
    first = fig.commit("Initial")
    fig.gca.title = "Second"
    fig.gca.ylabel = "Revenue"
    fig.commit("Retitle")
    log = fig.log
    assert_equal %w[Initial Retitle], log.map { |l| l[:message] }
    assert_equal ["replace /title", "add /ylabel"], log.last[:changes]
    fig.undo
    assert_equal "First", fig.gca.title
    assert_nil fig.gca.ylabel
    fig.redo
    assert_equal "Second", fig.gca.title
    fig.gca.title = "Uncommitted"
    fig.undo
    assert_equal "Second", fig.gca.title, "undo first discards uncommitted edits"
    fig.checkout(first[0, 6])
    assert_equal "First", fig.gca.title
    assert_raises(Rbplot::Error) { fig.undo }
    assert_valid_svg fig.to_svg
  end

  def test_new_commit_after_undo_drops_redo_branch
    fig = chart
    fig.commit("a")
    fig.gca.title = "b"
    fig.commit("b")
    fig.undo
    fig.gca.title = "c"
    fig.commit("c")
    assert_equal %w[a c], fig.log.map { |l| l[:message] }
    assert_raises(Rbplot::Error) { fig.redo }
  end

  def test_diff_against_revisions
    fig = chart
    fig.commit("a")
    fig.gca.title = "Changed"
    assert_equal [{ "op" => "replace", "path" => "/title", "value" => "Changed" }], fig.spec_diff("HEAD")
    refute fig.diff("HEAD").identical?
  end

  # Property: for every pair of cookbook specs, the generated JSON Patch turns one into the other.
  def test_spec_diff_round_trips_across_the_cookbook
    specs = Cookbook::RECIPES.first(24).map { |r| fig = nil; capture_io { fig = r.figure }; Rbplot::History.stringify(fig.to_spec) }
    specs.each_cons(2) do |a, b|
      ops = Rbplot::History.diff_specs(a, b)
      assert_equal b, Rbplot::Agent::JsonPatch.apply(a, ops)
    end
    edited = Marshal.load(Marshal.dump(specs.first))
    edited["title"] = "New"
    assert_equal 1, Rbplot::History.diff_specs(specs.first, edited).length
  end

  def test_rbplot_file_round_trip_and_data_stripping
    fig = chart
    fig.commit("Initial")
    fig.gca.title = "Second"
    fig.commit("Retitle")
    Dir.mktmpdir do |dir|
      path = File.join(dir, "c.rbplot")
      fig.save(path)
      doc = JSON.parse(File.read(path))
      assert_equal "rbplot/1", doc["format"]
      assert doc["history"][1].key?("patch")
      assert_equal "rbplot-verification/1", doc["verification"]["format"]
      loaded = Rbplot.load_chart(path)
      assert_equal %w[Initial Retitle], loaded.revisions.map(&:message)
      back = loaded.figure
      assert_equal "Second", back.gca.title
      back.undo
      assert_equal "First", back.gca.title

      fig.save(path, embed_data: false)
      stripped = File.read(path)
      refute_includes stripped, "[3,1,4,1]"
      refute_includes stripped.delete(" \n"), "[3.0,1.0,4.0,1.0]"
      assert_match(/"\$data":\s*"sha256:/, stripped)
      file = Rbplot.load_chart(path)
      refute file.data_embedded?
      assert_raises(Rbplot::Error) { file.figure }
    end
    assert_raises(Rbplot::Error) { Rbplot.load_chart('{"format":"other"}') }
  end
end

class TestNewAgentTools < Minitest::Test
  T = Rbplot::Agent::Tools

  def test_profile_recommend_inspect_verify_lint_compare_history
    s = T::SessionStore.new
    rows = [{ "region" => "N", "sales" => 3 }, { "region" => "S", "sales" => 5 }, { "region" => "E", "sales" => 4 }]
    prof = T.execute("rbplot_profile_data", { data: rows })
    assert prof[:ok]
    assert_equal "sales", prof[:data][:roles][:measure]

    rec = T.execute("rbplot_recommend_chart", { data: rows, format: "none" }, session: s)
    assert rec[:ok], rec[:error]
    id = rec[:data][:figure_id]

    scene = T.execute("rbplot_inspect_scene", { figure_id: id, kind: "rect" }, session: s)
    assert scene[:ok]
    assert(scene[:data][:elements].all? { |e| e[:kind] == "rect" && e[:bbox] })
    region = T.execute("rbplot_inspect_scene", { figure_id: id, region: { x: 0, y: 0, width: 5, height: 5 } }, session: s)
    assert_operator region[:data][:total], :<, scene[:data][:total] + 50

    assert T.execute("rbplot_verify", { figure_id: id }, session: s)[:data][:passed]

    lint = T.execute("rbplot_lint", { spec: { series: [{ type: "bar", x: %w[a b], y: [120, 130] }], ylim: [100, 140] } }, session: s)
    assert lint[:ok], lint[:error]
    fixed = lint[:data][:corrected_figure_id]
    assert fixed

    cmp = T.execute("rbplot_compare", { figure_ids: [id, fixed] }, session: s)
    assert cmp[:ok], cmp[:error]
    assert_equal 2, cmp[:data][:charts].length

    assert T.execute("rbplot_history", { figure_id: id, action: "commit", message: "v1" }, session: s)[:ok]
    s.fetch(id).gca.title = "Edited"
    diff = T.execute("rbplot_history", { figure_id: id, action: "diff" }, session: s)
    assert_equal "/title", diff[:data][:patch].first["path"]
    undo = T.execute("rbplot_history", { figure_id: id, action: "undo" }, session: s)
    assert undo[:ok]
    assert_nil s.fetch(id).gca.title
    refute T.execute("rbplot_history", { figure_id: id, action: "explode" }, session: s)[:ok]
  end
end

class TestLayoutFixesFromRecommend < Minitest::Test
  def test_scene_graph_marks_only_legend_items_as_legend
    fig = Rbplot.figure
    fig.gca.plot([1, 2], [1, 2], label: "a")
    fig.gca.plot([1, 2], [2, 1], label: "b")
    fig.gca.legend if fig.gca.respond_to?(:legend)
    els = fig.scene_graph[:elements]
    assert(els.any? { |e| !e[:in_legend] })
  end

  def test_facet_panels_fill_their_cells
    rows = %w[N S E W C].each_with_index.flat_map { |g, i| (1..6).map { |t| { "g" => g, "t" => t, "v" => i + t } } }
    fig = Rbplot.facet(rows, col: "g", kind: :line, x: "t", y: "v", col_wrap: 3)
    sg = Rbplot::Backends::SceneGraphBackend.new(fig)
    fig.render_to(sg)
    widths = sg.plot_areas.map { |a| a[:box][:width] }
    assert_operator widths.min, :>, fig.width / 3.0 * 0.7, "each panel uses most of its column"
    row0 = sg.plot_areas.first(3).map { |a| [a[:box][:y], a[:box][:height]] }.uniq
    assert_equal 1, row0.length, "panels in a row share one plot height"
  end
end
