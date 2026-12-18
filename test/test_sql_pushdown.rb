# frozen_string_literal: true

require_relative "test_helper"

# Rbplot::SQL against a real SQLite database (BUNDLE_WITH=integrations).
class TestSqlPushdown < Minitest::Test
  def setup
    begin
      require "active_record"
      require "sqlite3"
    rescue LoadError
      skip "activerecord and sqlite3 not installed (BUNDLE_WITH=integrations bundle install)"
    end
    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define do
      create_table(:rides, force: true) do |t|
        t.float :fare
        t.float :lng
        t.float :lat
        t.string :plan
      end
    end
    @model = Class.new(ActiveRecord::Base) do
      self.table_name = "rides"
      def self.name = "Ride"
    end
    rng = Random.new(9)
    @rows = Array.new(3000) do |i|
      { fare: (rng.rand**2) * 900 + (i % 97 == 0 ? 4000 : 0), lng: 72 + rng.rand * 6, lat: 18 + rng.rand * 6,
        plan: %w[free pro team][i % 3] }
    end
    @rows << { fare: nil, lng: nil, lat: 20.0, plan: "free" }
    @model.insert_all(@rows)
  end

  def selects
    queries = []
    sub = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| queries << p[:sql] if p[:sql].start_with?("SELECT") }
    yield
    queries
  ensure
    ActiveSupport::Notifications.unsubscribe(sub)
  end

  def fares
    @rows.filter_map { |r| r[:fare] }
  end

  def test_histogram_matches_in_memory
    queries = selects do
      h = Rbplot::SQL.histogram(@model.all, :fare, bins: 25)
      ref = Rbplot::Artist::HistogramSeries.new(fares, color: "#000", bins: 25)
      assert_equal ref.edges, h[:edges]
      assert_equal ref.counts.map(&:to_i), h[:counts]
    end
    assert_operator queries.length, :<=, 3
    refute queries.any? { |q| q.match?(/SELECT\s+"rides"\.\*|SELECT \* /) }, "never loads rows"
  end

  def test_hist_on_axes_and_grammar
    fig, ax = Rbplot.subplots
    s = ax.hist(@model.where(plan: "pro"), column: :fare, bins: 10)
    assert_in_delta 1000, s.counts.sum, 1e-9
    assert_equal "Fare", ax.xlabel
    assert_includes fig.to_svg, "<rect"
    g = Rbplot.grammar(@model.all).mark(:hist).encode(x: :fare)
    assert g.pushdown?
    assert_includes g.to_figure.to_svg, "<svg"
  end

  def test_box_stats_match_in_memory
    groups = Rbplot::SQL.box_stats(@model.all, :fare, by: :plan)
    assert_equal %w[free pro team], groups.map(&:first)
    groups.each do |plan, st|
      ref = Rbplot::Data.boxplot_stats(@rows.select { |r| r[:plan] == plan && r[:fare] }.map { |r| r[:fare] })
      %i[q1 median q3 whisker_low whisker_high min max].each { |k| assert_in_delta ref[k], st[k], 1e-9, "#{plan} #{k}" }
      assert_equal ref[:outliers].sort, st[:outliers].sort
    end
    fig, ax = Rbplot.subplots
    ax.boxplot(@model.all, column: :fare, by: :plan)
    assert_includes fig.to_svg, ">team<"
  end

  def test_datashade_from_relation
    fig, ax = Rbplot.subplots
    queries = selects do
      ax.datashade(@model.all, x: :lng, y: :lat)
      fig.to_png
    end
    assert_equal "Lng", ax.xlabel
    assert queries.any? { |q| q.include?("GROUP BY") }
    refute queries.any? { |q| q.match?(/SELECT\s+"rides"\.\*/) }
    counts = Rbplot::SQL.bin2d(@model.all, :lng, :lat, xlim: [72, 78.0001], ylim: [17.9999, 24], width: 40, height: 30)
    assert_equal 3000, counts.sum
  end

  def test_rejects_unknown_columns
    assert_raises(Rbplot::InvalidDataError) { Rbplot::SQL.histogram(@model.all, "fare; DROP TABLE rides") }
    assert_includes Rbplot::SQL.histogram(@model.all, Arel.sql("fare * 2"), bins: 5)[:edges].last.to_s, "9"
  end
end
