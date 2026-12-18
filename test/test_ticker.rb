# frozen_string_literal: true

require "minitest/autorun"
require "rbplot"

class TestTicker < Minitest::Test
  T = Rbplot::Ticker
  NICE_MANTISSAS = [1.0, 2.0, 2.5, 5.0].freeze

  def nice_step?(step)
    exp = Math.log10(step).floor
    mant = (step / 10.0**exp).round(6)
    NICE_MANTISSAS.any? { |q| (mant - q).abs < 1e-6 || (mant - q * 10).abs < 1e-6 }
  end

  def test_regression_previously_sparse_ranges
    assert_equal [-1.0, -0.5, 0.0, 0.5, 1.0], T.linear_ticks(-1.1, 1.1, target_count: 6)
    assert_equal [0.0, 50.0, 100.0, 150.0, 200.0, 250.0], T.linear_ticks(0, 298.2, target_count: 6)
    assert_equal [-1.0, 0.0, 1.0], T.linear_ticks(-1.1, 1.1, target_count: 4)
  end

  def test_float_noise_is_snapped
    ticks = T.linear_ticks(0.1, 0.35, target_count: 6)
    assert_equal [0.1, 0.15, 0.2, 0.25, 0.3], ticks
  end

  def test_degenerate_ranges_do_not_crash
    refute_empty T.linear_ticks(3, 3)
    refute_empty T.linear_ticks(0, 0)
    refute_empty T.linear_ticks(Float::NAN, 1)
    refute_empty T.linear_ticks(-Float::INFINITY, 1)
    refute_empty T.linear_ticks(1e-300, 2e-300)
    refute_empty T.linear_ticks(-1e300, 1e300)
  end

  # Property test: for many random ranges, ticks are inside the limits, evenly
  # spaced on a nice step, near the requested density, and include zero when spanned.
  def test_random_ranges_satisfy_tick_invariants
    rng = Random.new(20_261_218)
    800.times do
      scale = 10.0**rng.rand(-6.0..9.0)
      a = (rng.rand * 2 - 1) * scale
      b = a + rng.rand(0.05..20.0) * scale
      target = rng.rand(3..9)
      ticks = T.linear_ticks(a, b, target_count: target)
      ctx = "range=[#{a}, #{b}] target=#{target} ticks=#{ticks.inspect}"

      assert_operator ticks.size, :>=, 2, ctx
      assert_operator ticks.size, :<=, target * 2 + 1, ctx
      eps = (b - a) * 1e-6
      ticks.each { |t| assert(t >= a - eps && t <= b + eps, "tick #{t} outside #{ctx}") }

      steps = ticks.each_cons(2).map { |x, y| y - x }
      steps.each { |s| assert_in_delta steps.first, s, steps.first * 1e-6, ctx }
      assert nice_step?(steps.first), "step #{steps.first} not nice: #{ctx}"

      assert_includes ticks, 0.0, ctx if a < -steps.first && b > steps.first
    end
  end

  def test_datetime_ticks_align_to_calendar_boundaries
    start = Time.utc(2025, 1, 17, 9, 30).to_f

    monthly = T.datetime_ticks(start, start + 200 * 86_400)
    monthly.each do |t|
      time = Time.at(t).utc
      assert_equal 1, time.day
      assert_equal [0, 0, 0], [time.hour, time.min, time.sec]
    end

    weekly = T.datetime_ticks(start, start + 40 * 86_400)
    weekly.each { |t| assert_equal 1, Time.at(t).utc.wday, "weekly ticks must be Mondays" }

    yearly = T.datetime_ticks(start, start + 30 * 365 * 86_400)
    yearly.each { |t| assert_equal [1, 1], [Time.at(t).utc.month, Time.at(t).utc.day] }
  end

  def test_datetime_tick_count_stays_near_target
    start = Time.utc(2024, 3, 5).to_f
    [60, 3_600, 86_400, 7 * 86_400, 45 * 86_400, 400 * 86_400, 20 * 365 * 86_400].each do |span|
      ticks = T.datetime_ticks(start, start + span, target_count: 6)
      assert_operator ticks.size, :>=, 2, "span=#{span}"
      assert_operator ticks.size, :<=, 7, "span=#{span}"
      assert_equal ticks.sort, ticks
    end
  end
end
