# frozen_string_literal: true

require_relative "test_helper"

class TestModelPlots < Minitest::Test
  def norm(svg) = svg.gsub(/rp[0-9a-f]{8}/, "rp")

  def roundtrip(fig)
    assert_equal norm(fig.to_svg), norm(Rbplot.from_spec(fig.to_spec).to_svg)
  end

  def test_coefplot_and_forestplot
    fig, (a, b) = Rbplot.subplots(1, 2)
    rows = a.coefplot({ "age" => [0.4, 0.1], "income" => [1.0, 0.5, 1.5], "urban" => { estimate: -0.2, se: 0.05 } })
    assert_in_delta 0.4 - 1.959964 * 0.1, rows["age"][:lower], 1e-5
    assert_equal [-0.2 - 1.959964 * 0.05, -0.2 + 1.959964 * 0.05].map { _1.round(5) }, rows["urban"].values_at(:lower, :upper).map { _1.round(5) }
    pool = b.forestplot({ "A" => [0.5, 0.1], "B" => [0.3, 0.2] })
    assert_in_delta (0.5 / 0.01 + 0.3 / 0.04) / (1 / 0.01 + 1 / 0.04), pool[:estimate], 1e-12
    svg = fig.to_svg
    assert_includes svg, ">Pooled<"
    assert_includes svg, ">income<"
    roundtrip(fig)
  end

  def test_kaplan_meier_matches_reference
    # Freireich et al. 6-MP arm: survival 0.857 at 6, 0.807 at 7, 0.753 at 10 (Kaplan-Meier).
    t = [6, 6, 6, 6, 7, 9, 10, 10, 11, 13, 16, 17, 19, 20, 22, 23, 25, 32, 32, 34, 35]
    e = [1, 1, 1, 0, 1, 0, 1, 0, 0, 1, 1, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0]
    fig, ax = Rbplot.subplots
    table = ax.kaplan_meier(t, e)["Survival"]
    s = table.to_h { |r| [r[:time], r[:survival]] }
    assert_in_delta 0.8571, s[6.0], 1e-4
    assert_in_delta 0.8067, s[7.0], 1e-4
    assert_in_delta 0.7529, s[10.0], 1e-4
    assert table.all? { |r| r[:lower] <= r[:survival] + 1e-12 && r[:upper] >= r[:survival] - 1e-12 }
    roundtrip(fig)
  end

  def test_qq_bland_altman_and_partial_dependence
    _fig, (a, b, c) = Rbplot.subplots(1, 3)
    q = a.qqplot((1..99).map { |i| Rbplot::Stats.norm_ppf(i / 100.0) })
    assert_in_delta q[:theoretical][49], q[:sample][49], 0.02
    ba = b.bland_altman([10, 12, 14, 16], [9, 12, 13, 15])
    assert_in_delta 0.75, ba[:bias], 1e-12
    model = Object.new
    def model.predict(rows) = rows.map { |r| 2 * r[0] + r[1] }
    pd = c.partial_dependence(model, [[0.0, 1.0], [1.0, 3.0], [2.0, 5.0]], feature: 0, grid: 3)
    assert_equal [3.0, 5.0, 7.0], pd[:y]
    assert_equal "Feature 0", c.xlabel
  end

  def test_forecast_and_anomalies
    t = (0...60).map { |i| Time.utc(2020, 1, 1) + i * 30.44 * 86_400 }
    y = (0...60).map { |i| 100 + i + 10 * Math.sin(2 * Math::PI * i / 12) }
    fig, (a, b) = Rbplot.subplots(1, 2)
    f = a.forecast(t, y, horizon: 12)
    assert_equal 12, f[:season]
    assert_equal 12, f[:forecast].length
    widths = f[:upper].zip(f[:lower]).map { |u, l| u - l }
    assert widths.each_cons(2).all? { |p, q| q >= p - 1e-9 }, "bands widen"
    assert_in_delta 160 + 10 * Math.sin(0), f[:forecast][0], 6.0
    z = (0...80).map { |i| i * 0.5 }
    z[33] += 30
    assert_equal [33], b.anomalies((0...80).to_a, z)
    roundtrip(fig)
  end

  Quantity = Struct.new(:scalar, :units) do
    RATES = { "km/h" => 1.0, "mph" => 1.609344, "m" => 1.0, "km" => 1000.0 }.freeze
    def convert_to(u) = Quantity.new(scalar * RATES.fetch(units) / RATES.fetch(u), u)
  end

  def test_units_label_axes_and_convert_later_series
    fig, ax = Rbplot.subplots
    ax.plot([1, 2], [Quantity.new(10.0, "km/h"), Quantity.new(20.0, "km/h")], label: "car")
    s = ax.plot([1, 2], [Quantity.new(10.0, "mph"), Quantity.new(5.0, "mph")], label: "bike")
    ax.ylabel = "Speed"
    assert_in_delta 16.09344, s.y[0], 1e-9
    assert_includes fig.to_svg, ">Speed (km/h)<"
    fig2, ax2 = Rbplot.subplots
    ax2.scatter([Quantity.new(1, "km"), Quantity.new(2, "km")], [1, 2])
    assert_includes fig2.to_svg, ">km<"
  end

  def test_dataframe_accessor_with_hash_rows
    frame = Struct.new(:rows) do
      def to_a = rows
      def each(&) = rows.each(&)
    end
    klass = Class.new do
      include Rbplot::FrameAccessor::Hook
      def initialize(rows) = @rows = rows
      def to_a = @rows
      def first(*a) = @rows.first(*a)
      def each(&) = @rows.each(&)
      def map(&) = @rows.map(&)
      def empty? = @rows.empty?
      def length = @rows.length
    end
    _ = frame
    df = klass.new([{ "plan" => "pro", "mrr" => 10 }, { "plan" => "free", "mrr" => 4 }])
    fig = Rbplot::FrameAccessor.new(df.to_a).bar(x: :plan, y: :mrr, title: "MRR")
    assert_includes fig.to_svg, ">MRR<"
    assert_respond_to df, :rbplot
  end
end
