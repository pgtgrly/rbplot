# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "date"
require "rbplot"
require_relative "golden_gallery"

# Chart Spec v1 is the single interchange format: whichever API built a figure
# (object API, pyplot, grammar, facets, tidy data), `fig.to_spec` must survive a
# JSON round trip and rebuild a pixel-identical figure through Rbplot.from_spec.
class TestSpecRoundTrip < Minitest::Test
  ROWS = [
    { day: "Fri", tier: "Pro", rev: 42 }, { day: "Mon", tier: "Pro", rev: 28 },
    { day: "Wed", tier: "Pro", rev: 35 }, { day: "Fri", tier: "Ent", rev: 91 },
    { day: "Mon", tier: "Ent", rev: 64 }, { day: "Wed", tier: "Ent", rev: 78 }
  ].freeze

  EXTRA = {
    "grammar_bar" => lambda {
      Rbplot.grammar(ROWS, title: "Revenue").mark(:bar)
            .encode(x: :day, y: :rev, color: :tier, sort: :calendar, aggregate: :sum).to_figure
    },
    "grammar_line" => -> { Rbplot.grammar(ROWS).mark(:line).encode(x: :day, y: :rev, color: :tier, sort: :calendar).to_figure },
    "tidy_hue_scatter" => lambda {
      fig, ax = Rbplot.subplots
      ax.scatter(ROWS, x: :rev, y: :rev, hue: :tier)
      fig
    },
    "tidy_line" => lambda {
      fig, ax = Rbplot.subplots
      ax.plot(ROWS, x: :day, y: :rev, hue: :tier)
      fig
    },
    "pyplot" => lambda {
      plt = Rbplot::Pyplot
      plt.figure
      plt.plot([1, 2, 3], [3, 1, 2], "o--", label: "a")
      plt.title("P")
      plt.legend
      fig = plt.gcf
      plt.close
      fig
    },
    "facet" => -> { Rbplot.facet(ROWS, col: :tier, kind: :bar, x: :day, y: :rev) },
    "reference_lines" => lambda {
      fig, ax = Rbplot.subplots
      ax.plot([1, 2, 3], [1, 4, 9])
      ax.axhline(5, label: "target")
      ax.annotate("peak", xy: [3, 9])
      ax.axvspan(1.5, 2.5)
      fig
    },
    "date_hash" => lambda {
      fig, ax = Rbplot.subplots
      ax.plot({ Date.new(2025, 1, 1) => 3, Date.new(2025, 2, 1) => 5, Date.new(2025, 3, 1) => 4 })
      fig
    },
    "polar" => lambda {
      fig, ax = Rbplot.subplots(projection: :polar)
      ax.plot([0, 1, 2, 3], [1, 2, 1, 2])
      fig
    },
    "twin_axes" => lambda {
      fig, ax = Rbplot.subplots
      ax.plot([1, 2, 3], [1, 2, 3])
      ax.twinx.plot([1, 2, 3], [30, 10, 20])
      fig
    }
  }.freeze

  GoldenGallery::CHARTS.merge(EXTRA).each do |name, builder|
    define_method("test_round_trip_#{name}") do
      fig = Rbplot::Style.context(:impeccable) { builder.call }
      json = JSON.generate(fig.to_spec)
      rebuilt = Rbplot::Style.context(:impeccable) { Rbplot.from_spec(JSON.parse(json)) }
      diff = Rbplot.diff(fig, rebuilt, pixel: true)
      assert diff.structural_identical?, "#{name}: #{diff.to_markdown}"
      assert_operator diff.pixel_diff[:diff_ratio], :<=, 0.0005, "#{name}: #{diff.to_markdown}"
    end
  end

  def test_exported_series_use_ruby_parameter_names
    fig, ax = Rbplot.subplots
    ax.bar(%w[A B], [3, 5], show_values: true, color: "#0f766e")
    series = fig.to_spec[:series].first
    assert_equal({ type: "bar", x: %w[A B], y: [3, 5], show_values: true, color: "#0f766e" }, series)
  end

  def test_hand_written_spec_can_use_any_ruby_keyword
    spec = { "series" => [{ "type" => "scatter", "x" => [1, 2, 3], "y" => [3, 1, 2],
                            "marker" => "solid_square", "edgecolor" => "#111111", "rasterize" => false }] }
    assert_empty Rbplot.validate_spec(spec)
    svg = Rbplot.from_spec(spec).to_svg
    assert_includes svg, "<rect"
  end

  def test_unknown_series_key_still_gets_did_you_mean
    diags = Rbplot.validate_spec({ "series" => [{ "type" => "bar", "x" => %w[A], "y" => [1], "shwo_values" => true }] })
    refute_empty diags
    assert_match(/show_values/, diags.map { |d| d[:suggestion].to_s }.join)
  end

  def test_unserializable_values_raise_a_clear_error
    fig, ax = Rbplot.subplots
    ax.plot([1, 2], [3, 4], label: Object.new)
    assert_raises(Rbplot::SpecError) { fig.to_spec }
  end

  def test_grammar_to_spec
    spec = Rbplot.grammar(ROWS).mark(:bar).encode(x: :day, y: :rev).to_spec
    assert_equal "rbplot.spec.v1", spec[:schema]
    refute_empty spec[:series]
  end
end
