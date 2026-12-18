# frozen_string_literal: true

require_relative "test_helper"

class TestCore < Minitest::Test
  def test_color_resolution_and_validation
    assert_equal "#e50000", Rbplot::Color.resolve(:red)
    assert_equal "#d62728", Rbplot::Color.resolve(:r)
    assert_equal "#1f77b4", Rbplot::Color.resolve(:C0)
    assert_equal "#ff00aa", Rbplot::Color.resolve("#f0a")
    assert_equal "#123456", Rbplot::Color.resolve("#123456")
    assert_equal "#123456", Rbplot::Color.resolve("#123456ff")
    assert_equal "#000000", Rbplot::Color.resolve("black")
    assert_equal [255, 0, 170], Rbplot::Color.hex_to_rgb("#ff00aa")

    assert_raises(Rbplot::InvalidColorError) { Rbplot::Color.resolve(:definitely_not_a_color) }
    assert_raises(Rbplot::InvalidColorError) { Rbplot::Color.resolve("#zzzzzz") }
    assert Rbplot::Color.valid?(:lavender)
    refute Rbplot::Color.valid?(:bogus_color)
  end

  def test_colormaps_and_luminance
    Rbplot::Color::COLORMAPS.each_key do |name|
      lo = Rbplot::Color.colormap(name, 0.0)
      mid = Rbplot::Color.colormap(name, 0.5)
      hi = Rbplot::Color.colormap(name, 1.0)
      assert_match(/\A#[0-9a-f]{6}\z/, lo)
      assert_match(/\A#[0-9a-f]{6}\z/, mid)
      assert_match(/\A#[0-9a-f]{6}\z/, hi)
    end
    assert_raises(Rbplot::InvalidStyleError) { Rbplot::Color.colormap(:unknown_map, 0.5) }
    assert_operator Rbplot::Color.luminance("#ffffff"), :>, 0.9
    assert_operator Rbplot::Color.luminance("#000000"), :<, 0.1
  end

  def test_themes
    %i[default rails matplotlib dark publication minimal].each do |name|
      theme = Rbplot::Theme.resolve(name)
      assert_equal name, theme.name
      refute_empty theme.palette
    end

    custom = Rbplot::Theme.resolve(:rails).with(title_size: 18)
    assert_equal 18, custom.title_size
    assert_raises(Rbplot::InvalidStyleError) { Rbplot::Theme.resolve(:neon_90s) }
  end

  def test_scales
    log = Rbplot::Scale.build(:log)
    assert_in_delta 2.0, log.transform(100), 1e-9
    assert_in_delta 100.0, log.inverse(2.0), 1e-9
    refute log.valid_value?(0)
    refute log.valid_value?(-5)
    assert_raises(Rbplot::InvalidDataError) { log.transform(0) }

    sym = Rbplot::Scale.build(:symlog, linthresh: 1.0)
    assert_in_delta 0.0, sym.transform(0.0), 1e-9
    assert_in_delta 100.0, sym.inverse(sym.transform(100.0)), 1e-6
    assert_in_delta(-100.0, sym.inverse(sym.transform(-100.0)), 1e-6)

    dt = Rbplot::Scale.build(:datetime)
    d = Date.new(2026, 6, 15)
    epoch = dt.transform(d)
    assert_equal 2026, dt.inverse(epoch).year
  end

  def test_ticker_edge_cases_and_formatting
    # Zero span (constant data) never crashes (replaces old Math.log FloatDomainError)
    ticks = Rbplot::Ticker.linear_ticks(5.0, 5.0)
    assert ticks.length >= 2

    # Tiny fractional span
    tiny = Rbplot::Ticker.linear_ticks(0.0, 0.1)
    assert tiny.length >= 2
    assert_operator tiny.first, :>=, 0.0
    assert_operator tiny.last, :<=, 0.1 + 1e-9

    # Log decades
    lt = Rbplot::Ticker.log_ticks(1.0, 10_000.0)
    assert_includes lt, 10.0
    assert_includes lt, 1000.0

    # DateTime ticks
    t0 = Time.utc(2026, 1, 1).to_f
    t1 = Time.utc(2026, 1, 31).to_f
    d_ticks = Rbplot::Ticker.datetime_ticks(t0, t1)
    assert d_ticks.length >= 2
    assert_match(/\A[A-Z][a-z]{2} \d{1,2}, 2026\z/, Rbplot::Ticker.format_datetime(d_ticks.first, t1 - t0))

    assert_equal "$1,500", Rbplot::Ticker.format_number(1500, style: :currency)
    assert_equal "25%", Rbplot::Ticker.format_number(0.25, style: :percent)
    assert_equal "2.5M", Rbplot::Ticker.format_number(2_500_000, style: :compact)
  end

  def test_data_adapter_and_boxplot_stats
    # Rails-style Date hash
    h = { Date.new(2026, 1, 1) => 10, Date.new(2026, 1, 2) => 25 }
    norm = Rbplot::Data.normalize_xy(h)
    assert norm[:temporal]
    assert_equal [10.0, 25.0], norm[:y]

    # Categorical hash
    cat = Rbplot::Data.normalize_xy({ "Paid" => 42, "Pending" => 7 })
    assert_equal %w[Paid Pending], cat[:categories]
    assert_equal [42.0, 7.0], cat[:y]

    assert_raises(Rbplot::InvalidDataError) { Rbplot::Data.normalize_xy([1, 2], [1]) }

    stats = Rbplot::Data.boxplot_stats([10, 12, 13, 14, 15, 16, 18, 50])
    assert_equal [50.0], stats[:outliers]
    assert_in_delta 14.5, stats[:median], 1e-6
  end

  def test_gridspec_layout_and_spans
    gs = Rbplot::GridSpec.new(2, 2, height_ratios: [2, 1], wspace: 0.0, hspace: 0.0)
    top = gs[0, 0..1].position
    bl = gs[1, 0].position
    br = gs[1, 1].position

    assert_in_delta 1.0, top[:width], 1e-9
    assert_in_delta 2.0 / 3.0, top[:height], 1e-9
    assert_in_delta 0.5, bl[:width], 1e-9
    assert_in_delta 0.5, br[:left], 1e-9

    assert_raises(Rbplot::LayoutError) { gs[2, 0] }
    assert_raises(Rbplot::LayoutError) { Rbplot::GridSpec.from_index(2, 2, 5) }
  end
end
