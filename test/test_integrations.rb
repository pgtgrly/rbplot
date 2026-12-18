# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "rbplot"

# Numo::NArray and Polars inputs across the plotting API and spec export.
# These gems are optional: install them with `BUNDLE_WITH=integrations bundle install`
# (CI runs this in a dedicated job). Without them the tests skip.
class TestIntegrations < Minitest::Test
  def require_gem(name)
    require name
  rescue LoadError
    skip "#{name} not installed (BUNDLE_WITH=integrations bundle install)"
  end

  def test_numo_vectors_matrices_and_spec_export
    require_gem "numo/narray"
    x = Numo::DFloat.linspace(0, 10, 40)
    y = Numo::NMath.sin(x)
    z = Numo::DFloat.new(12, 12).seq / 144.0

    fig, axs = Rbplot.subplots(2, 3, figsize: [9, 5])
    axs[0][0].plot(x, y)
    axs[0][1].scatter(x, y, c: y)
    axs[0][2].hist(Numo::DFloat.new(300).seq % 17)
    axs[1][0].heatmap(z)
    axs[1][1].contourf(Numo::DFloat.linspace(0, 1, 12), Numo::DFloat.linspace(0, 1, 12), z)
    axs[1][2].bar(%w[a b c], Numo::Int32[3, 5, 2])
    assert_includes fig.to_svg, "<svg"

    rebuilt = Rbplot.from_spec(JSON.parse(JSON.generate(fig.to_spec)))
    assert Rbplot.diff(fig, rebuilt).structural_identical?
  end

  def test_numo_vector_fields_and_confusion_matrix
    require_gem "numo/narray"
    g = Numo::DFloat.linspace(-1, 1, 8)
    u = Numo::DFloat.new(8, 8).seq / 64.0
    fig, (a, b, c) = Rbplot.subplots(1, 3, figsize: [9, 3])
    a.quiver(g, g, u, u)
    b.streamplot(g, g, u, -u)
    c.confusion_matrix(Numo::Int32[[5, 1], [2, 7]])
    assert_includes fig.to_svg, "<svg"
  end

  def test_rails_install_generator
    require_gem "rails"
    require "rails/generators"
    require "tmpdir"
    require "stringio"
    require "generators/rbplot/install/install_generator"

    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "app/javascript/controllers"))
      out = StringIO.new
      prev = $stdout
      $stdout = out
      begin
        Rbplot::Generators::InstallGenerator.start(["--theme=adaptive"], destination_root: root)
      ensure
        $stdout = prev
      end
      init = File.read(File.join(root, "config/initializers/rbplot.rb"))
      assert_includes init, "Rbplot::Rails.default_theme = :adaptive"
      assert File.exist?(File.join(root, "app/javascript/controllers/rbplot_brush_controller.js"))
    end
  end

  def test_grammar_pushes_aggregation_into_sql
    require_gem "active_record"
    require_gem "sqlite3"
    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define { create_table(:rbplot_orders) { |t| t.string :day; t.string :tier; t.float :total } }
    model = Class.new(ActiveRecord::Base) { self.table_name = "rbplot_orders" }
    rows = Array.new(500) { |i| { day: %w[Mon Tue Wed][i % 3], tier: %w[Pro Ent][i % 2], total: (i % 7) * 2.0 } }
    model.insert_all(rows)

    sql = []
    sub = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| sql << p[:sql] }
    grammar = Rbplot.grammar(model.all).mark(:bar).encode(x: :day, y: :total, color: :tier, aggregate: :sum)
    assert grammar.pushdown?
    fig = grammar.to_figure
    ActiveSupport::Notifications.unsubscribe(sub)
    assert(sql.any? { |q| q.include?("GROUP BY") && q.include?("SUM(") }, sql.inspect)
    refute(sql.any? { |q| q.match?(/SELECT "rbplot_orders"\.\* FROM/) }, "rows must not be loaded")

    expected = rows.group_by { |r| [r[:day], r[:tier]] }.transform_values { |rs| rs.sum { |r| r[:total] } }
    drawn = fig.to_spec[:series].sum { |s| Array(s[:y] || s[:values]).flatten.grep(Numeric).sum }
    assert_in_delta expected.values.sum, drawn, 1e-6

    count_fig = Rbplot.grammar(model.where(tier: "Pro")).mark(:line).encode(x: :day, aggregate: :count).to_figure
    assert_includes count_fig.to_svg, "<svg"
  end

  def test_active_support_time_zones_and_components
    require_gem "active_support"
    require "active_support/time"
    Time.zone = "Asia/Kolkata"
    keys = (0...10).map { |d| Time.zone.local(2025, 3, 1) + d.days }
    fig, ax = Rbplot.subplots
    ax.plot(keys.zip((0...10).to_a).to_h)
    assert_equal "Asia/Kolkata", ax.time_zone.name
    ax.compute_ticks(:x, ax.compute_limits(:x)).each { |t| assert_equal 0, Time.zone.at(t).hour }
    assert_instance_of Rbplot::TimeZones::Named, Rbplot::TimeZones.resolve("America/New_York")
    assert_includes fig.to_svg, "Mar"
  ensure
    Time.zone = nil if Time.respond_to?(:zone=)
  end

  def test_polars_dataframes_everywhere
    require_gem "polars"
    df = Polars::DataFrame.new(
      { "day" => %w[Mon Tue Wed Mon Tue Wed], "tier" => %w[a a a b b b], "rev" => [1, 3, 2, 4, 6, 5] }
    )
    fig, ax = Rbplot.subplots
    ax.plot(df, x: :day, y: :rev, hue: :tier)
    assert_includes fig.to_svg, "<svg"

    rebuilt = Rbplot.from_spec(JSON.parse(JSON.generate(fig.to_spec)))
    assert Rbplot.diff(fig, rebuilt, pixel: true).identical?

    assert_includes Rbplot.grammar(df).mark(:bar).encode(x: :day, y: :rev, color: :tier, aggregate: :sum).to_svg, "<svg"
    assert_includes Rbplot.auto(df).to_svg, "<svg"
    assert_includes Rbplot.dashboard(df) { |d| d.bar(x: :day, y: :rev) }.to_html, "<script"

    series_fig, series_ax = Rbplot.subplots
    series_ax.plot(df["rev"])
    assert_includes series_fig.to_svg, "<svg"
  end

  def test_polars_frame_accessor
    require_gem "polars"
    Rbplot::FrameAccessor.install!
    df = Polars::DataFrame.new({ "plan" => %w[pro free pro team], "mrr" => [10, 4, 12, 30] })
    fig = df.rbplot.bar(x: "plan", y: "mrr", title: "MRR by plan")
    svg = fig.to_svg
    assert_includes svg, ">MRR by plan<"
    assert_includes svg, ">team<"
    assert_includes df.rbplot.hist(x: "mrr").to_svg, "<svg"
  end

  # ruby-units and ActiveSupport both patch Date#+ and recurse forever when loaded together,
  # so the units checks run in their own Ruby process.
  def test_ruby_units_and_unitwise_axes
    script = <<~RUBY
      begin
        require "ruby-units"; require "unitwise"
      rescue LoadError
        puts "SKIP"; exit
      end
      require "rbplot"
      fig, ax = Rbplot.subplots
      ax.plot([1, 2], [Unit.new("10 km/h"), Unit.new("20 km/h")], label: "car")
      bike = ax.plot([1, 2], [Unit.new("5 mph"), Unit.new("10 mph")], label: "bike")
      _, ax2 = Rbplot.subplots
      line = ax2.plot([1, 2], [Unitwise(3, "kilometer"), Unitwise(2500, "meter")])
      puts [bike.y[0].round(5), fig.to_svg.include?(">km/h<"), line.y].inspect
    RUBY
    lib = File.expand_path("../lib", __dir__)
    out = IO.popen([RbConfig.ruby, "-I", lib, "-e", script], err: %i[child out], &:read)
    skip "ruby-units or unitwise not installed (BUNDLE_WITH=integrations bundle install)" if out.include?("SKIP")
    assert_equal "[8.04672, true, [3.0, 2.5]]", out.lines.last.to_s.strip, out
  end
end
