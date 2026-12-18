# frozen_string_literal: true

require "minitest/autorun"
require "rexml/document"
require "rbplot"

class TestPolishAndThemes < Minitest::Test
  LONG = ["Enterprise Accounts", "Mid-Market Segment", "Small Business", "Self-Serve",
          "Partners", "Government", "Education", "Healthcare"].freeze

  def test_polish_labels_few_lines_directly
    fig, ax = Rbplot.subplots
    %w[North South East].each_with_index { |n, i| ax.plot([1, 2, 3], [i, i + 2, i + 1], label: n) }
    changes = fig.polish!
    assert_equal 1, changes.size
    assert ax.direct_labels
    assert_includes fig.to_svg, "North"
  end

  def test_polish_respects_explicit_legend
    fig, ax = Rbplot.subplots
    %w[a b].each_with_index { |n, i| ax.plot([1, 2], [i, i + 1], label: n) }
    ax.legend(loc: :upper_left)
    assert_empty fig.polish!
  end

  def test_polish_fixes_truncated_bars_and_crowded_labels
    fig, ax = Rbplot.subplots
    ax.bar(LONG, (1..8).to_a)
    ax.set_ylim(3, 9)
    changes = fig.polish!.join(" ")
    assert_match(/zero/, changes)
    assert_match(/angled/, changes)
    assert_equal 0.0, ax.ylim[0]
  end

  def test_polish_formats_rates_as_percentages
    fig, ax = Rbplot.subplots
    ax.plot([1, 2, 3], [0.12, 0.18, 0.15], label: "Conversion rate")
    fig.polish!
    assert_includes fig.to_svg, "15%"
  end

  def test_dense_scatter_fades_automatically_and_passes_critique
    alphas = [100, 1500, 8000].map do |n|
      fig, ax = Rbplot.subplots
      s = ax.scatter((1..n).to_a, (1..n).to_a)
      refute_includes fig.critique.issues.map(&:code), :overplotting_scatter
      s.alpha
    end
    assert_equal alphas.sort.reverse, alphas
    _, ax = Rbplot.subplots
    assert_equal 0.9, ax.scatter((1..5000).to_a, (1..5000).to_a, alpha: 0.9).alpha
  end

  def test_brand_themes_are_accessible_in_light_and_dark
    %w[#c2410c #0f766e #7c3aed #475569 #fbbf24 #111111].each do |brand|
      [false, true].each do |dark|
        theme = Rbplot::Theme.from_brand(brand, dark: dark)
        assert Rbplot::Color.cvd_safe_palette?(theme.palette.first(4)), "#{brand} dark=#{dark}"
        theme.palette.each { |c| assert_operator Rbplot::Color.contrast_ratio(c, theme.figure_facecolor), :>=, 2.95 }
        assert_operator Rbplot::Color.contrast_ratio(theme.text_color, theme.figure_facecolor), :>=, 7.0
      end
    end
  end

  def test_registered_brand_theme_is_usable_by_name
    Rbplot::Theme.from_brand("#be123c", name: :test_brand)
    fig, ax = Rbplot.subplots(theme: :test_brand)
    ax.bar(%w[a b], [1, 2])
    assert_includes fig.to_svg, "#be123c"
  ensure
    Rbplot::Theme.registered.delete(:test_brand)
  end

  def test_oklch_round_trip
    %w[#c2410c #0f766e #ffffff #000000 #7c3aed].each do |hex|
      assert_equal hex, Rbplot::Color.oklch(*Rbplot::Color.to_oklch(hex))
    end
  end

  def build_bars(values)
    fig, ax = Rbplot.subplots
    ax.bar(%w[Q1 Q2 Q3 Q4], values, show_values: true)
    ax.plot([0, 1, 2, 3], values.map { |v| v * 0.8 })
    fig
  end

  def test_transition_tweens_series_and_is_valid_svg
    svg = Rbplot.transition(build_bars([120, 165, 218, 284]), build_bars([140, 150, 260, 300]))
    REXML::Document.new(svg)
    assert_operator svg.scan('attributeName="height"').size, :>=, 3
    assert_includes svg, 'attributeName="d"'
  end

  def test_transition_falls_back_to_crossfade
    a, ax = Rbplot.subplots
    ax.plot([1, 2, 3])
    b, bx = Rbplot.subplots
    bx.pie([1, 2])
    svg = Rbplot.transition(a, b)
    REXML::Document.new(svg)
    assert_includes svg, 'attributeName="opacity"'
  end
end
