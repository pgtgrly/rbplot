# frozen_string_literal: true

require_relative "test_helper"
require "date"

class TestAdmin < Minitest::Test
  def require_gem(*names)
    names.each { |n| require n }
  rescue LoadError, NameError => e
    skip "#{names.join(', ')} not available (BUNDLE_WITH=integrations bundle install): #{e.message[0, 80]}"
  end

  Result = Struct.new(:columns, :rows)

  DAYS = (0...6).map { |i| Date.new(2025, 1, 1) + i }

  def test_tables_from_common_shapes
    assert_equal %w[x y], Rbplot::Admin.table({ "a" => 1 }).columns
    assert_equal [[DAYS[0], "pro", 3]], Rbplot::Admin.table({ [DAYS[0], :pro] => 3 }).rows
    assert_equal %w[day n], Rbplot::Admin.table([{ day: DAYS[0], n: 1 }]).columns
    assert_equal [[1, 2]], Rbplot::Admin.table(Result.new(%w[a b], [[1, 2]])).rows
    assert_raises(Rbplot::InvalidDataError) { Rbplot::Admin.table(42) }
  end

  def test_chart_kinds_follow_blazer
    cases = {
      [%w[day signups], DAYS.map { |d| [d, 3] }] => :line,
      [%w[day a b], DAYS.map { |d| [d, 1, 2.5] }] => :line,
      [%w[day plan n], DAYS.map { |d| [d, "pro", 2] }] => :line_by_series,
      [%w[country users], [["IN", 5], ["US", 3]]] => :bar,
      [%w[country pie], [["IN", 5], ["US", 3]]] => :pie,
      [%w[country plan n], [["IN", "pro", 5], ["US", "free", 3]]] => :bar_by_series,
      [%w[height weight], [[1.7, 60], [1.8, 75]]] => :scatter,
      [%w[name latitude longitude], [["Pune", 18.5, 73.8]]] => :map,
      [%w[a b c d], [["x", "y", "z", 1]]] => nil
    }
    cases.each do |(cols, rows), kind|
      actual = Rbplot::Admin.chart_kind(Rbplot::Admin::Table.new(cols, rows))
      kind ? assert_equal(kind, actual, cols.inspect) : assert_nil(actual, cols.inspect)
    end
  end

  def test_figures_for_each_kind
    {
      line: { DAYS[0] => 3, DAYS[1] => 5, DAYS[2] => 4 },
      line_by_series: DAYS.first(3).flat_map { |d| [[[d, "web"], 2], [[d, "ios"], 3]] }.to_h,
      bar: { "Pune" => 4, "Delhi" => 7 },
      bar_by_series: { %w[Pune pro] => 4, %w[Pune free] => 9, %w[Delhi pro] => 7 },
      scatter: Result.new(%w[x y], [[1, 2], [2, 4], [3, 5]]),
      map: Result.new(%w[city lat lng], [["Pune", 18.5, 73.8], ["Delhi", 28.6, 77.2]])
    }.each do |kind, data|
      fig = Rbplot::Admin.figure(data, title: kind.to_s)
      refute_nil fig, kind
      svg = fig.to_svg
      assert_includes svg, "<svg", kind
      assert_equal kind, Rbplot::Admin.chart_kind(Rbplot::Admin.table(data)) unless %i[line_by_series bar_by_series].include?(kind)
    end
    assert_nil Rbplot::Admin.figure(Result.new(%w[a], []))
    assert_includes Rbplot::Admin.chart(Result.new(%w[a b c d], [["x", "y", "z", 1]])), "No chartable data"
  end

  def test_chart_picks_webgl_for_large_results
    small = Rbplot::Admin.chart({ DAYS[0] => 1, DAYS[1] => 2 })
    assert_includes small, "rp-widget"
    big = (0...25_000).to_h { |i| [Time.utc(2025, 1, 1) + i * 60, Math.sin(i / 100.0)] }
    assert_includes Rbplot::Admin.chart(big), %(class="rp-gl")
    assert_includes Rbplot::Admin.chart(big, interactive: false), "<svg"
    assert_includes Rbplot::Admin.sparkline({ "a" => 1, "b" => 3, "c" => 2 }), "<svg"
  end

  def test_active_admin_arbre_component
    require_gem "arbre"
    Rbplot::Admin.define!
    html = Arbre::Context.new { rbplot({ "Pune" => 4, "Delhi" => 7 }, title: "Signups", interactive: false) }.to_s
    assert_includes html, %(class="rbplot-admin-chart")
    assert_includes html, "<svg"
    refute_includes html, "&lt;svg", "chart HTML is not escaped"
  end

  def test_administrate_field_and_partials
    require_gem "action_view", "administrate/field/base"
    Rbplot::Admin.define!
    field_class = Administrate::Field::RbplotChart
    assert_equal ["fields/rbplot_chart"], field_class.partial_prefixes.first(1)
    refute field_class.searchable?
    data = { DAYS[0] => 3, DAYS[1] => 5, DAYS[2] => 4 }
    field = field_class.new(:signups, data, :show, chart: :line, title: "Signups", interactive: false)
    assert_includes field.chart_html, "<svg"

    views = File.expand_path("../gems/rbplot-admin/lib/rbplot/admin/views", __dir__)
    lookup = ActionView::LookupContext.new([views])
    view = ActionView::Base.with_empty_template_cache.new(lookup, {}, nil)
    show = view.render(partial: "fields/rbplot_chart/show", locals: { field: field })
    index = view.render(partial: "fields/rbplot_chart/index", locals: { field: field })
    assert_includes show, "Signups"
    assert_includes index, "<svg"
  end

  def test_avo_field
    require_gem "active_support/all", "action_view", "view_component", "avo"
    Rbplot::Admin.define!
    klass = Avo::Fields::RbplotChartField
    assert_equal "rbplot_chart", klass.get_field_name
    assert_includes Avo::Fields::FieldManager.build.all.map { |f| f[:name] }, "rbplot_chart"
    field = klass.new(:revenue, chart: :bar, title: "Revenue", interactive: false)
    refute field.show_on_edit, "charts are hidden on forms"
    refute field.show_on_new
    field.define_singleton_method(:value) { { "Jan" => 3, "Feb" => 5 } }
    assert_includes field.chart_html, "Revenue"
    assert_includes field.sparkline_html, "<svg"
    # Show/index components need the booted Avo engine (Turbo, helpers); covered by the
    # Rails app check in test/integration/avo_app.rb.
  end

  def test_blazer_results_and_rules_agree
    require_gem "rails", "blazer"
    kinds = { "line" => :line, "line2" => :line_by_series, "bar" => :bar, "bar2" => :bar_by_series,
              "pie" => :pie, "scatter" => :scatter }
    [
      [%w[day n], DAYS.map { |d| [d.to_time, 2] }],
      [%w[day plan n], DAYS.map { |d| [d.to_time, "pro", 2] }],
      [%w[city n], [["Pune", 1], ["Delhi", 2]]],
      [%w[city plan n], [["Pune", "pro", 1]]],
      [%w[city pie], [["Pune", 1]]],
      [%w[x y], [[1, 2], [3, 4]]]
    ].each do |cols, rows|
      source = Struct.new(:settings, :smart_columns).new({}, {})
      result = Blazer::Result.new(source, cols, rows, nil, nil, false)
      assert_equal kinds.fetch(result.chart_type), Rbplot::Admin.chart_kind(Rbplot::Admin.table(result)), cols.inspect
      assert_includes Rbplot::Admin::Blazer.figure(result).to_svg, "<svg"
    end
  end
end
