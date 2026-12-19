# frozen_string_literal: true

require_relative "test_helper"

class TestResponsive < Minitest::Test
  def bars
    fig = Rbplot.figure(title: "Renewables (%)")
    fig.gca.bar(%w[Norway Brazil Canada Germany Kenya], [98, 89, 68, 52, 91])
    fig
  end

  def test_two_layouts_switched_by_container_query
    html = bars.to_responsive_html(breakpoint: 600)
    assert_equal 2, html.scan("<svg").length
    assert_includes html, "container-type:inline-size"
    assert_includes html, "@container (max-width:600px)"
    assert_equal html, bars.to_responsive_html(breakpoint: 600), "deterministic"
  end

  def test_narrow_layout_turns_category_bars_horizontal
    spec = Rbplot::Responsive.narrow_spec(bars.to_spec, width: 400)
    ser = (spec[:series] || spec[:axes].first[:series]).first
    assert_equal "barh", ser[:type]
    assert_equal %w[Norway Brazil Canada Germany Kenya], ser[:y]
    assert_equal 400, spec[:width]
    narrow = Rbplot.from_spec(spec)
    assert_equal :passed, narrow.verify[:bar_lengths_proportional].status
  end

  def test_short_or_numeric_bars_are_left_alone
    fig = Rbplot.figure
    fig.gca.bar(%w[a b], [1, 2])
    assert_equal "bar", Rbplot::Responsive.narrow_spec(fig.to_spec)[:series].first[:type]
  end

  def test_no_zero_line_through_category_axes
    fig = Rbplot.figure
    fig.gca.barh(%w[a b c d], [3, 1, 4, 2])
    lines = fig.scene_graph[:elements].select { |e| e[:kind] == :line && e[:stroke] == fig.theme.zero_line_color }
    assert(lines.none? { |l| l[:bbox][:height].zero? && l[:bbox][:width] > 100 }, "no horizontal zero line across the bars")
  end
end
