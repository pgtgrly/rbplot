# frozen_string_literal: true

require_relative "test_helper"

# Equivalence tests for the optional rbplot-native extension: every native path must give
# exactly what the pure-Ruby code gives. Run with: rake test:native (builds native/ first).
class TestNative < Minitest::Test
  def setup
    skip "rbplot-native is not loaded (rake test:native)" unless Rbplot::Native.loaded?
    @rng = Random.new(42)
  end

  def ruby(&block)
    result = nil
    Rbplot::Native.disable { result = block.call }
    result
  end

  def series(n, ints: false, gaps: false)
    xs = Array.new(n) { |i| ints ? i : i * 0.37 }
    ys = Array.new(n) do |i|
      v = Math.sin(i / 50.0) * 100 + @rng.rand * 10
      v = v.round if ints
      v = Float::NAN if gaps && (i % 97).zero?
      v
    end
    [xs, ys]
  end

  def test_lttb_matches_ruby
    [[5000, false, false], [5000, true, false], [12_345, false, true], [10, false, false]].each do |n, ints, gaps|
      xs, ys = series(n, ints: ints, gaps: gaps)
      [3, 100, 999].each do |t|
        expected = ruby { Rbplot::Data.downsample_lttb(xs, ys, threshold: t) }
        actual = Rbplot::Data.downsample_lttb(xs, ys, threshold: t)
        assert_equal expected[0], actual[0], "lttb x n=#{n} t=#{t}"
        assert_equal expected[1].map(&:to_s), actual[1].map(&:to_s), "lttb y n=#{n} t=#{t}"
      end
    end
  end

  def test_lttb_falls_back_for_non_numeric
    xs = Array.new(50) { |i| "x#{i}" }
    assert_nil Rbplot::Native.lttb(xs, Array.new(50, 1.0), 10)
  end

  def test_minmax_matches_ruby
    xs, ys = series(20_000, gaps: true)
    ys[0] = 5.0 # Ruby needs a finite first value in a bucket
    times = xs.map { |x| Time.at(1_700_000_000 + x * 60) }
    [xs, times].each do |xv|
      expected = ruby { Rbplot::Data.downsample_minmax(xv, ys, buckets: 700) }
      actual = Rbplot::Data.downsample_minmax(xv, ys, buckets: 700)
      assert_equal expected[0], actual[0]
      assert_equal expected[1].map(&:to_s), actual[1].map(&:to_s)
    end
  end

  def stamp_all(canvas, marks)
    marks.each { |m| canvas.stamp(*m[0, 5], shape: m[5]) }
    canvas
  end

  def test_canvas_matches_ruby
    marks = Array.new(3000) do
      [@rng.rand * 220 - 10, @rng.rand * 160 - 10, 0.3 + @rng.rand * 6, [@rng.rand(256), @rng.rand(256), @rng.rand(256)],
       0.05 + @rng.rand * 0.9, @rng.rand < 0.3 ? :square : :disc]
    end
    marks << [Float::NAN, 3.0, 2.0, [1, 2, 3], 0.5, :disc] << [5.0, 5.0, 300.0, [1, 2, 3], 0.5, :disc]
    [nil, [31, 119, 180]].each do |mono|
      ruby_canvas = stamp_all(Rbplot::Raster::Canvas.new(200, 140, mono: mono), marks)
      native_canvas = stamp_all(Rbplot::Native::Canvas.new(200, 140, mono: mono), marks)
      assert_equal ruby_canvas.to_rgba.b, native_canvas.to_rgba.b, "canvas mono=#{mono.inspect}"
      assert_equal ruby_canvas.to_png, native_canvas.to_png
    end
    # Constant alpha (the common case) re-uses the cached log kernel.
    marks = Array.new(2000) { [@rng.rand * 200, @rng.rand * 140, 2.5, [0, 0, 0], 0.2, :disc] }
    r = stamp_all(Rbplot::Raster::Canvas.new(200, 140, mono: [0, 0, 0]), marks)
    n = stamp_all(Rbplot::Native::Canvas.new(200, 140, mono: [0, 0, 0]), marks)
    assert_equal r.to_rgba.b, n.to_rgba.b
  end

  def render_png(&block)
    fig, ax = Rbplot.subplots(figsize: [5, 3.5])
    block.call(ax)
    fig.to_png(scale: 1)
  end

  def test_datashade_matches_ruby
    xs = Array.new(30_000) { @rng.rand * 4 - 2 }
    ys = xs.map { |x| x**3 + @rng.rand - 0.5 }
    ys[10] = nil
    ys[11] = Float::NAN
    %i[log linear eq_hist].each do |how|
      [0, 1].each do |spread|
        expected = ruby { render_png { |ax| ax.datashade(xs, ys, how: how, spread: spread) } }
        assert_equal expected, render_png { |ax| ax.datashade(xs, ys, how: how, spread: spread) }, "points how=#{how} spread=#{spread}"
      end
    end
    lx = (0...4000).map { |i| i * 0.01 }
    ly = lx.map { |x| Math.sin(x * 3) + @rng.rand * 0.2 }
    expected = ruby { render_png { |ax| ax.datashade(lx, ly, kind: :line) } }
    assert_equal expected, render_png { |ax| ax.datashade(lx, ly, kind: :line) }
  end

  def test_dense_scatter_matches_ruby
    xs = Array.new(8000) { @rng.rand }
    ys = Array.new(8000) { @rng.rand }
    c = Array.new(8000) { @rng.rand }
    expected = ruby { render_png { |ax| ax.scatter(xs, ys, alpha: 0.3) } }
    assert_equal expected, render_png { |ax| ax.scatter(xs, ys, alpha: 0.3) }
    expected = ruby { render_png { |ax| ax.scatter(xs, ys, c: c, cmap: :viridis) } }
    assert_equal expected, render_png { |ax| ax.scatter(xs, ys, c: c, cmap: :viridis) }
  end

  def test_kde_matches_ruby
    vals = Array.new(5000) { @rng.rand * 10 + (@rng.rand < 0.3 ? 20 : 0) }
    expected = ruby { Rbplot::Artist::MathHelpers.gaussian_kde(vals, gridsize: 120) }
    actual = Rbplot::Artist::MathHelpers.gaussian_kde(vals, gridsize: 120)
    assert_equal expected[:y], actual[:y]
    assert_equal expected[:x], actual[:x]
  end

  def test_force_layout_matches_ruby
    edges = Array.new(120) { ["n#{@rng.rand(60)}", "n#{@rng.rand(60)}"] }.reject { |a, b| a == b }
    expected = ruby { render_png { |ax| ax.network(edges, seed: 3) } }
    assert_equal expected, render_png { |ax| ax.network(edges, seed: 3) }
  end

  def test_descriptions_match_ruby
    xs, ys = series(30_000, gaps: true)
    ints = series(5000, ints: true)
    datasets = [[xs, ys], ints, [(1..40).to_a, Array.new(40) { |i| i.even? ? 3 : 3.5 }], [[1, 2], [5.0, nil]],
                [Array.new(7) { |i| i }, [1, 1, 1, 1, 1, 1, 50]], [[], []]]
    datasets.each do |dx, dy|
      [:line, :scatter].each do |kind|
        build = lambda do
          fig, ax = Rbplot.subplots
          kind == :line ? ax.plot(dx, dy, label: "s") : ax.scatter(dx, dy, label: "s")
          d = fig.describe
          [d.alt_text, d.axes, d.insights]
        end
        assert_equal ruby(&build), build.call, "describe #{kind} n=#{dx.length}"
      end
    end
  end

  def test_finite_minmax_matches_ruby
    [[3, 1.5, nil, Float::NAN, -2, "x", Float::INFINITY], [], [nil], [2, 2.0, 1, 1.0], [Rational(1, 3), 2]].each do |vals|
      expected = ruby { Rbplot::Data.finite_minmax(vals) }
      actual = Rbplot::Data.finite_minmax(vals)
      assert_equal expected.map(&:inspect), actual.map(&:inspect), vals.inspect
    end
  end

  def test_disable_restores_state
    Rbplot::Native.disable do
      refute Rbplot.native?
      assert_equal Rbplot::Raster::Canvas, Rbplot::Raster.canvas_class
    end
    assert Rbplot.native?
    assert_equal Rbplot::Native::Canvas, Rbplot::Raster.canvas_class
  end
end
