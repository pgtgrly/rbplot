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
end
