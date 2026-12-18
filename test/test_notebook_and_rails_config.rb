# frozen_string_literal: true

require "minitest/autorun"
require "rbplot"

class TestNotebookAndRailsConfig < Minitest::Test
  class View
    include Rbplot::Rails::Helpers
  end

  def teardown
    Rbplot::Notebook.interactive = nil
    Rbplot::Rails.default_theme = nil
  end

  def figure
    fig, ax = Rbplot.subplots
    ax.title = "Revenue"
    ax.bar(%w[a b], [1, 2])
    fig
  end

  def test_figure_mimebundle_offers_html_svg_and_alt_text
    formats, metadata = figure.to_iruby_mimebundle
    assert_equal({}, metadata)
    assert_includes formats["image/svg+xml"], "<svg"
    assert_includes formats["text/html"], "<script"
    assert_match(/Revenue/, formats["text/plain"])
  end

  def test_mimebundle_respects_include_and_static_mode
    assert_equal ["image/svg+xml"], figure.to_iruby_mimebundle(include: ["image/svg+xml"]).first.keys
    Rbplot::Notebook.interactive = false
    refute figure.to_iruby_mimebundle.first.key?("text/html")
  end

  def test_grammar_and_dashboard_display_in_notebooks
    rows = [{ a: "x", b: 1 }, { a: "y", b: 2 }]
    assert_includes Rbplot.grammar(rows).mark(:bar).encode(x: :a, y: :b).to_iruby_mimebundle.first.keys, "image/svg+xml"
    dash = Rbplot.dashboard(rows) { |d| d.bar(x: :a, y: :b) }
    assert_includes dash.to_iruby_mimebundle.first["text/html"], "<script"
  end

  def test_rails_helpers_follow_configured_default_theme
    default_svg = View.new.rbplot_bar_chart({ "a" => 1, "b" => 2 })
    Rbplot::Rails.default_theme = :dark
    dark_svg = View.new.rbplot_bar_chart({ "a" => 1, "b" => 2 })
    refute_equal default_svg.to_s[/fill="#[0-9a-f]{6}"/], dark_svg.to_s[/fill="#[0-9a-f]{6}"/]
    assert_includes dark_svg.to_s, Rbplot::Theme.resolve(:dark).figure_facecolor
  end
end
