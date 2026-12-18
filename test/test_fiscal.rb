# frozen_string_literal: true

require_relative "test_helper"

class TestFiscal < Minitest::Test
  def teardown
    Rbplot.config.reset!
  end

  def test_year_and_quarter
    assert_equal [2026, 1], Rbplot::Fiscal.year_and_quarter(Date.new(2025, 4, 1), start: 4)
    assert_equal [2026, 4], Rbplot::Fiscal.year_and_quarter(Date.new(2026, 3, 31), start: 4)
    assert_equal [2025, 1], Rbplot::Fiscal.year_and_quarter(Date.new(2025, 4, 1), start: 4, label: :start)
    assert_equal [2026, 1], Rbplot::Fiscal.year_and_quarter(Time.utc(2025, 10, 1), start: 10)
    assert_equal [2025, 3], Rbplot::Fiscal.year_and_quarter(Date.new(2025, 8, 9), start: 1)
    assert_raises(Rbplot::InvalidStyleError) { Rbplot::Fiscal.start_month(13) }
  end

  def test_quarterly_rollup
    data = { Date.new(2025, 4, 2) => 10, Date.new(2025, 6, 30) => 5, Date.new(2025, 7, 1) => 1, Date.new(2026, 1, 9) => 2 }
    assert_equal({ "Q1 FY26" => 15.0, "Q2 FY26" => 1.0, "Q4 FY26" => 2.0 }, Rbplot::Fiscal.quarterly(data, start: 4))
    assert_equal({ "FY26" => 18.0 }, Rbplot::Fiscal.yearly(data, start: 4))
  end

  def test_axes_label_fiscal_quarters
    Rbplot.configure { |c| c.fiscal_year_start = 4 }
    fig, ax = Rbplot.subplots(figsize: [9, 3])
    months = (0...24).map { |i| Time.utc(2024, 4, 1) + i * 30.44 * 86_400 }
    ax.plot(months, (0...24).map { |i| i * 3 + 10 })
    svg = fig.to_svg
    assert_includes svg, ">Q1 FY25<"
    assert_includes svg, ">Q3<"
    refute_includes svg, ">Jul<"
  end

  def test_per_axes_setting_overrides_config
    fig, ax = Rbplot.subplots(figsize: [9, 3])
    ax.fiscal_year_start = 10
    ax.plot((0...30).map { |i| Time.utc(2023, 10, 1) + i * 30.44 * 86_400 }, (0...30).to_a)
    assert_match(/>Q1 FY24</, fig.to_svg)
  end

  def test_calendar_holidays
    fig, ax = Rbplot.subplots(figsize: [9, 2.6])
    data = (0...365).to_h { |i| [Date.new(2025, 1, 1) + i, (i * 7) % 11] }
    s = ax.calendar_heatmap(data, holidays: :in)
    assert_equal "Independence Day", s.holidays[Date.new(2025, 8, 15)]
    assert_includes fig.to_svg, "Aug 15, 2025 (Independence Day)"
    custom = ax.calendar_heatmap(data, holidays: { "2025-11-08" => "Diwali" }).holidays
    assert_equal({ Date.new(2025, 11, 8) => "Diwali" }, custom)
  end

  def test_widget_locale_follows_config
    Rbplot.configure { |c| c.locale = :in }
    fig, ax = Rbplot.subplots
    ax.plot([1, 2], [100_000, 2_500_000])
    assert_includes fig.to_interactive_html, %(var RP_LOCALE = "en-IN")
    assert_includes fig.to_webgl_html, %(var RP_LOCALE = "en-IN")
  end
end
