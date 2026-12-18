# frozen_string_literal: true

require "minitest/autorun"
require "zlib"
require "rbplot"
require_relative "golden_gallery"

class TestLayoutAndFormatting < Minitest::Test
  def teardown
    Rbplot.config.reset!
  end

  # --- Layout invariants (checked on the scene graph) -------------------------

  LONG_CATS = ["Enterprise Accounts", "Mid-Market Segment", "Small Business", "Self-Serve Trials",
               "Partners & Resellers", "Government", "Education", "Healthcare Providers"].freeze

  STRESS = {
    "long_categories" => lambda {
      fig, ax = Rbplot.subplots(figsize: [4, 3])
      ax.bar(LONG_CATS, (1..8).map { |i| i * 1_234_567 }, show_values: true)
      fig
    },
    "long_legend" => lambda {
      fig, ax = Rbplot.subplots
      7.times { |i| ax.plot([1, 2, 3], [i, i + 1, i * 2], label: "Series with a fairly long name #{i}") }
      ax.legend
      fig
    },
    "long_title" => lambda {
      fig, ax = Rbplot.subplots(figsize: [5, 3])
      ax.title = "A very long title that goes on and on and should wrap rather than run off the edge of the canvas"
      ax.subtitle = "And a long subtitle that needs to wrap on a narrow figure as well, without colliding"
      ax.plot([1, 3, 2])
      fig
    },
    "direct_labels" => lambda {
      fig, ax = Rbplot.subplots
      4.times { |i| ax.plot([1, 2, 3], [i, i + 1, i * 2], label: "segment #{i}") }
      ax.direct_labels = true
      fig
    },
    "barh_long" => lambda {
      fig, ax = Rbplot.subplots
      ax.barh(LONG_CATS, (1..8).to_a)
      fig
    }
  }.freeze

  def text_problems(fig)
    sg = fig.scene_graph
    w = sg[:canvas][:width]
    h = sg[:canvas][:height]
    texts = sg[:texts].reject { |t| t[:text].to_s.strip.empty? }
    problems = texts.filter_map do |t|
      b = t[:bbox]
      "off canvas: #{t[:text].inspect}" if b[:x] < -1 || b[:y] < -1 || b[:x] + b[:width] > w + 1 || b[:y] + b[:height] > h + 1
    end
    texts.combination(2) do |a, c|
      ab = a[:bbox]
      cb = c[:bbox]
      ix = [ab[:x] + ab[:width], cb[:x] + cb[:width]].min - [ab[:x], cb[:x]].max
      iy = [ab[:y] + ab[:height], cb[:y] + cb[:height]].min - [ab[:y], cb[:y]].max
      problems << "overlap: #{a[:text].inspect} / #{c[:text].inspect}" if ix > 1.0 && iy > 1.0
    end
    problems
  end

  GoldenGallery::CHARTS.merge(STRESS).each do |name, builder|
    define_method("test_no_text_overlaps_or_overflow_#{name}") do
      assert_empty text_problems(builder.call), name
    end
  end

  # --- Backend parity ---------------------------------------------------------

  def pdf_strings(pdf)
    body = pdf[/4 0 obj\n<< \/Length (\d+) \/Filter \/FlateDecode >>\nstream\n/n]
    start = pdf.index(body) + body.bytesize
    ops = Zlib::Inflate.inflate(pdf.byteslice(start, Regexp.last_match(1).to_i))
    ops.scan(/\((.*?)(?<!\\)\) Tj/m).flatten.map { |s| s.gsub(/\\([()\\])/, '\1') }
  end

  %w[bar_values line_legend datetime_axis grouped_bar].each do |name|
    define_method("test_svg_pdf_and_scene_graph_carry_the_same_text_#{name}") do
      fig = GoldenGallery::CHARTS[name].call
      scene = fig.scene_graph[:texts].map { |t| t[:plain_text] || t[:text] }.reject(&:empty?).sort
      svg = fig.to_svg.scan(%r{<text[^>]*>(.*?)</text>}m).flatten.map { |s| s.gsub(/<[^>]+>/, "") }
                .map { |s| s.gsub("&amp;", "&").gsub("&lt;", "<").gsub("&gt;", ">") }.reject(&:empty?).sort
      assert_equal scene, svg, "#{name}: SVG text differs from scene graph"
      pdf = pdf_strings(fig.to_pdf).reject(&:empty?).sort
      assert_equal scene.size, pdf.size, "#{name}: PDF draws a different number of strings"
    end
  end

  # --- Number formatting ------------------------------------------------------

  def fmt(v, style = :auto)
    Rbplot::Ticker.format_number(v, style: style)
  end

  def test_auto_groups_thousands_but_not_years
    assert_equal "57,500", fmt(57_500)
    assert_equal "2025", fmt(2025)
    assert_equal "-12,000", fmt(-12_000)
    assert_equal "1.23M", fmt(1_234_567)
  end

  def test_locales_and_indian_grouping
    Rbplot.config.locale = :de
    assert_equal "57.500,5", fmt(57_500.5, :grouped)
    assert_equal "1.234 €", fmt(1234.5, :eur)
    Rbplot.config.locale = :in
    assert_equal "12,34,567", fmt(1_234_567, :grouped)
    assert_equal "2.5Cr", fmt(25_000_000, :compact)
  end

  def test_currency_si_and_bytes
    assert_equal "₹4.5Cr", fmt(45_000_000, :inr)
    assert_equal "₹95,000", fmt(95_000, :inr)
    assert_equal "$1.5M", fmt(1_500_000, :currency)
    Rbplot.config.currency = "GBP"
    assert_equal "£999", fmt(999, :currency)
    assert_equal "4.7k", fmt(4700, :si)
    assert_equal "12µ", fmt(0.000012, :si)
    assert_equal "1.5 MiB", fmt(1_572_864, :bytes)
  end

  def test_spec_accepts_new_formatters
    spec = { "yformatter" => "inr", "series" => [{ "type" => "bar", "x" => %w[a b], "y" => [150_000, 2_500_000] }] }
    assert_empty Rbplot.validate_spec(spec)
    assert_includes Rbplot.from_spec(spec).to_svg, "₹"
  end

  # --- Dates ------------------------------------------------------------------

  def test_concise_date_labels
    start = Time.utc(2024, 11, 17, 9, 30).to_f
    days = Rbplot::Ticker.datetime_ticks(start, start + 40 * 86_400)
    assert_equal ["Nov 18", "25", "Dec 2", "9", "16", "23"], Rbplot::Ticker.datetime_labels(days)
    months = Rbplot::Ticker.datetime_ticks(start, start + 200 * 86_400)
    assert_equal ["Dec 2024", "2025", "Feb", "Mar", "Apr", "May", "Jun"], Rbplot::Ticker.datetime_labels(months)
    hours = Rbplot::Ticker.datetime_ticks(start, start + 20 * 3600)
    assert_includes Rbplot::Ticker.datetime_labels(hours), "Nov 18"
  end

  def test_date_ticks_follow_time_zone
    start = Time.utc(2025, 3, 1).to_f
    ticks = Rbplot::Ticker.datetime_ticks(start, start + 5 * 86_400, tz: "+05:30")
    ticks.each { |t| assert_equal [0, 0], [Time.at(t).getlocal("+05:30").hour, Time.at(t).getlocal("+05:30").min] }

    Rbplot.config.time_zone = "-08:00"
    fig, ax = Rbplot.subplots
    ax.plot([Time.utc(2025, 3, 1, 9), Time.utc(2025, 3, 3, 20)], [1, 2])
    assert_includes fig.to_svg, "Mar 1"
  end

  def test_unknown_zone_name_without_active_support_is_a_clear_error
    skip "ActiveSupport loaded" if defined?(::ActiveSupport::TimeZone)
    assert_raises(Rbplot::InvalidStyleError) { Rbplot::TimeZones.resolve("Asia/Kolkata") }
  end

  # --- Text metrics -----------------------------------------------------------

  def test_text_metrics_and_wrapping
    assert_in_delta 33.36, Rbplot::TextMetrics.width("57,500", size: 10.5) + 1.25, 1.5
    assert_operator Rbplot::TextMetrics.width("WWW", size: 10), :>, Rbplot::TextMetrics.width("iii", size: 10) * 3
    lines = Rbplot::TextMetrics.wrap("one two three four five six seven eight nine ten", size: 12, max_width: 80)
    assert_equal 2, lines.size
    assert lines.last.end_with?("…")
    lines.each { |l| assert_operator Rbplot::TextMetrics.width(l, size: 12), :<=, 80 }
  end

  # --- Constrained layout -----------------------------------------------------

  def test_grid_rows_and_columns_align
    fig, axs = Rbplot.subplots(2, 2, figsize: [8, 5])
    axs[0][0].plot([1, 2, 3], [1_000_000, 2_000_000, 1_500_000], label: "revenue")
    axs[0][0].legend
    axs[0][1].bar(%w[a b], [1, 2])
    axs[1][0].scatter([1, 2], [3, 4])
    axs[1][1].plot([1, 2], [10, 20])
    axs[1][1].ylabel = "Users"
    boxes = fig.scene_graph[:plot_areas].map { |a| a[:box] }
    assert_equal boxes[0][:y], boxes[1][:y]
    assert_equal boxes[0][:height], boxes[1][:height]
    assert_equal boxes[0][:x], boxes[2][:x]
    assert_equal boxes[1][:x], boxes[3][:x]
  end
end
