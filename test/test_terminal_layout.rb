# frozen_string_literal: true

require_relative "test_helper"

class TestTerminalLayout < Minitest::Test
  BRAILLE_GRID_DOTS = /[\u2801\u2808\u2804\u2820]/

  def bar_text
    fig, ax = Rbplot.subplots(figsize: [6, 3.8])
    ax.bar(%w[Mon Tue Wed Thu Fri], [120, 165, 218, 190, 284], show_values: true)
    fig.to_terminal(color: false, cols: 60)
  end

  def test_every_bar_value_label_is_shown
    out = bar_text
    %w[120 165 218 190 284].each { |v| assert_includes out, v }
  end

  def test_gridlines_are_light_dots_on_the_tick_label_rows
    rows = bar_text.lines
    %w[300 250 200 150 100 50].each do |tick|
      row = rows.find { |l| l =~ /^\s*#{tick}\u00b7/ }
      refute_nil row, "gridline row for #{tick} should start with its tick label"
      assert_operator row.count("\u00b7"), :>=, 3
    end
    refute_match BRAILLE_GRID_DOTS, rows.join, "gridlines should not be drawn as Braille dots"
  end

  def test_legend_swatches_are_separated_from_labels
    fig, ax = Rbplot.subplots(figsize: [6, 3.8])
    x = (0..40).map { |i| i / 4.0 }
    ax.plot(x, x.map { |v| Math.sin(v) }, label: "sin")
    ax.plot(x, x.map { |v| Math.cos(v) }, label: "cos")
    ax.legend
    legend = fig.to_terminal(color: false, cols: 60).lines.find { |l| l.include?("sin") && l.include?("cos") }
    refute_nil legend
    assert_match(/sin\s/, legend)
  end
end
