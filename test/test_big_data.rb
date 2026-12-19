# frozen_string_literal: true

require "minitest/autorun"
require "zlib"
require "rbplot"
require_relative "test_helper"

# Large-data behaviour: dense scatter layers are rasterized into one embedded
# image on SVG / HTML / PDF / PNG, and long lines are LTTB-downsampled.
class TestBigData < Minitest::Test
  def dense_points(n, seed = 42)
    r = Random.new(seed)
    xs = Array.new(n) { r.rand * 100 }
    [xs, xs.map { |x| x * 0.4 + (r.rand - 0.5) * 30 }]
  end

  def dense_figure(n, **opts)
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    xs, ys = dense_points(n)
    ax.scatter(xs, ys, s: 1.5, alpha: 0.3, **opts)
    fig
  end

  def test_dense_scatter_svg_is_one_image_not_thousands_of_circles
    svg = dense_figure(20_000).to_svg
    assert_includes svg, "<image"
    assert_includes svg, 'xmlns:xlink="http://www.w3.org/1999/xlink"'
    assert_operator svg.scan("<circle").size, :<, 50
    assert_operator svg.bytesize, :<, 400_000, "20k-point SVG should stay small"
  end

  def test_rasterize_false_keeps_vector_markers
    svg = dense_figure(5_000, rasterize: false).to_svg
    refute_includes svg, "<image"
    assert_operator svg.scan("<circle").size, :>=, 5_000
  end

  def test_small_scatter_stays_vector
    svg = dense_figure(300).to_svg
    refute_includes svg, "<image"
  end

  def test_rasterize_true_forces_image_even_when_small
    svg = dense_figure(50, rasterize: true).to_svg
    assert_includes svg, "<image"
  end

  def test_dense_scatter_pdf_embeds_image_with_soft_mask
    pdf = dense_figure(10_000).to_pdf
    assert pdf.include?("/Subtype /Image".b), "missing image XObject"
    assert pdf.include?("/SMask".b), "missing soft mask"
    image = pdf[%r{/XObject << /(\w*Im1) \d+ 0 R}, 1]
    refute_nil image, "image not in page resources"
    ops = pdf_page_ops(pdf)
    assert_includes ops, "/#{image} Do", "content stream must paint the image"

    # Every xref offset must point at the start of its object.
    xref_at = pdf[/startxref\n(\d+)/, 1].to_i
    entries = pdf.byteslice(xref_at, pdf.bytesize - xref_at).scan(/^(\d{10}) 00000 n $/).flatten.map(&:to_i)
    entries.each_with_index do |off, i|
      assert pdf.byteslice(off, 20).start_with?("#{i + 1} 0 obj".b), "xref entry #{i + 1} is wrong"
    end
  end

  def test_dense_scatter_png_and_interactive_html_render
    fig = dense_figure(10_000)
    assert fig.to_png.start_with?("\x89PNG".b)
    html = fig.to_interactive_html
    assert_includes html, "<image"
    assert_includes html, "<script"
  end

  def test_colormapped_dense_scatter_rasterizes
    fig, ax = Rbplot.subplots
    xs, ys = dense_points(8_000)
    ax.scatter(xs, ys, c: xs, s: 1.5)
    assert_includes fig.to_svg, "<image"
  end

  def test_canvas_mono_compositing_matches_source_over
    canvas = Rbplot::Raster::Canvas.new(8, 8, mono: [255, 0, 0])
    3.times { canvas.stamp(4.0, 4.0, 2.0, nil, 0.5) }
    rgba = canvas.to_rgba
    center = (4 * 8 + 4) * 4
    # Three 50% layers: 1 - 0.5^3 = 0.875 -> 223
    assert_in_delta 223, rgba.getbyte(center + 3), 2
    assert_equal 255, rgba.getbyte(center)
    assert_equal 0, rgba.getbyte(3), "far corner stays transparent"
  end

  def test_canvas_png_round_trips
    canvas = Rbplot::Raster::Canvas.new(16, 10)
    canvas.stamp(8.0, 5.0, 3.0, [10, 20, 30], 1.0, shape: :square)
    png = canvas.to_png
    assert png.start_with?(Rbplot::Raster::PNG_SIGNATURE)
    assert_equal [16, 10], png.byteslice(16, 8).unpack("N2")
  end

  def test_million_point_line_is_downsampled
    n = 1_000_000
    xs = Array.new(n) { |i| i.to_f }
    ys = xs.map { |x| Math.sin(x / 5000.0) }
    fig, ax = Rbplot.subplots
    ax.plot(xs, ys)
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    svg = fig.to_svg
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t
    assert_operator svg.bytesize, :<, 200_000
    assert_operator elapsed, :<, 15.0
  end

  def test_datashade_million_points_renders_constant_size_everywhere
    r = Random.new(3)
    xs = Array.new(200_000) { r.rand }
    ys = xs.map { |x| x * x + r.rand * 0.1 }
    fig, ax = Rbplot.subplots
    shade = ax.datashade(xs, ys, how: :eq_hist)
    svg = fig.to_svg
    assert_includes svg, "<image"
    assert_operator svg.bytesize, :<, 600_000
    assert_operator shade.counts_max, :>, 1
    assert fig.to_png.start_with?("\x89PNG".b)
    assert_includes fig.to_pdf, "/SMask".b
    refute_empty fig.to_terminal
  end

  def test_datashade_lines_break_on_nan
    ts = [0, 1, 2, Float::NAN, 0, 1, 2]
    vs = [0, 1, 0, Float::NAN, 1, 0, 1]
    fig, ax = Rbplot.subplots
    ax.datashade(ts, vs, kind: :line, spread: 1)
    assert_includes fig.to_svg, "<image"
  end

  def test_minmax_downsampling_keeps_every_spike
    n = 50_000
    xs = (0...n).map(&:to_f)
    ys = Array.new(n, 0.0)
    spikes = [1_234, 20_001, 41_999]
    spikes.each { |i| ys[i] = 100.0 }
    ys[33_333] = -50.0
    dx, dy = Rbplot::Data.downsample_minmax(xs, ys, buckets: 500)
    assert_operator dx.length, :<=, 2000
    spikes.each { |i| assert_includes dx, i.to_f }
    assert_includes dy, -50.0
    assert_equal dx.sort, dx
  end

  def test_raster_canvas_class_is_pluggable
    custom = Class.new(Rbplot::Raster::Canvas)
    Rbplot::Raster.canvas_class = custom
    created = []
    custom.define_method(:initialize) { |*a, **k| created << a; super(*a, **k) }
    fig, ax = Rbplot.subplots
    ax.scatter((1..5000).to_a, (1..5000).to_a)
    fig.to_svg
    refute_empty created
  ensure
    Rbplot::Raster.canvas_class = nil
  end

  # --- Million-point scatters: density images ---------------------------------------

  def blob(n, seed = 11)
    r = Random.new(seed)
    xs = Array.new(n) { r.rand * 10 }
    [xs, xs.map { |x| x * 0.5 + r.rand * 3 }]
  end

  def density_png_pixels(fig)
    png = fig.to_png
    assert png.start_with?(Rbplot::Raster::PNG_SIGNATURE)
    png
  end

  def test_aggregation_kicks_in_above_the_threshold_only
    limit = Rbplot::Artist::ScatterSeries::AGGREGATE_THRESHOLD
    xs, ys = blob(limit + 1)
    _, ax = Rbplot.subplots
    above = ax.scatter(xs, ys)
    assert above.aggregated?
    _, ax = Rbplot.subplots
    at = ax.scatter(xs.first(limit), ys.first(limit))
    refute at.aggregated?, "exactly the threshold still draws markers"
  end

  def test_integer_and_boolean_aggregate_options
    xs, ys = blob(3_000)
    _, ax = Rbplot.subplots
    assert ax.scatter(xs, ys, aggregate: 1_000).aggregated?
    refute ax.scatter(xs, ys, aggregate: 10_000).aggregated?
    assert ax.scatter(xs.first(10), ys.first(10), aggregate: true).aggregated?
  end

  def test_aggregate_false_and_rasterize_false_opt_out
    xs, ys = blob(60_000)
    fig, ax = Rbplot.subplots
    s = ax.scatter(xs, ys, aggregate: false, s: 1)
    refute s.aggregated?
    assert_includes fig.to_svg, "<image" # still the stamped marker layer
    _, ax = Rbplot.subplots
    refute ax.scatter(xs, ys, rasterize: false).aggregated?
    _, ax = Rbplot.subplots
    refute ax.scatter(xs, ys, c: Array.new(xs.length) { |i| i.even? ? "red" : "blue" }).aggregated?,
           "per-point colour lists keep markers"
  end

  def test_aggregated_scatter_is_one_image_and_small
    xs, ys = blob(200_000)
    fig, ax = Rbplot.subplots
    ax.scatter(xs, ys)
    svg = fig.to_svg
    assert_equal 1, svg.scan("<image").size
    assert_operator svg.scan("<circle").size, :<, 20
    assert_operator svg.bytesize, :<, 200_000
    assert_operator fig.to_png.bytesize, :<, 150_000
    assert_operator fig.to_interactive_html.bytesize, :<, 250_000
    assert_includes fig.to_pdf, "/SMask".b
    assert_operator ax.series.first.density_max, :>, 1
  end

  def test_scene_graph_records_one_density_element
    xs, ys = blob(60_000)
    fig, ax = Rbplot.subplots
    ax.scatter(xs, ys)
    els = fig.scene_graph[:elements]
    dens = els.select { |e| e[:kind] == :density_image }
    assert_equal 1, dens.size
    assert_equal 60_000, dens.first[:point_count]
    assert_operator els.count { |e| e[:kind] == :marker }, :<, 50
  end

  def test_terminal_draws_coarse_density_cells
    xs, ys = blob(60_000)
    fig, ax = Rbplot.subplots
    ax.scatter(xs, ys)
    refute_empty fig.to_terminal
  end

  def test_non_finite_and_nil_values_are_skipped
    xs, ys = blob(60_000)
    xs[0] = Float::NAN
    ys[1] = Float::INFINITY
    ys[2] = nil
    xs[3] = -Float::INFINITY
    fig, ax = Rbplot.subplots
    s = ax.scatter(xs, ys)
    assert s.aggregated?
    assert_includes fig.to_svg, "<image"
    assert density_png_pixels(fig)
    b = s.data_bounds
    assert(b.values.all?(&:finite?))
  end

  def test_density_counts_every_finite_point_once
    xs = [0.5, 1.5, 1.5, Float::NAN, 0.5, 9.0]
    ys = [0.5, 0.5, 0.5, 1.0, Float::INFINITY, 0.5]
    params = [0.0, 1.0, 2.0, 1.0, 0.0, 0.0] # 2 x 2 pixels over [0, 2] x [0, 2]
    counts, = Rbplot::Density.bin(xs, ys, params, 2, 2)
    assert_equal [0, 0, 1, 2], counts
    assert_equal [1, 1, 1, 1], Rbplot::Density.box_sum([0, 0, 0, 1], 2, 2, 1)
  end

  def test_date_axis_scatter_aggregates_with_date_ticks
    t0 = Time.utc(2024, 1, 1)
    r = Random.new(2)
    times = Array.new(60_000) { |i| t0 + i * 600 }
    vals = times.map { r.rand }
    fig, ax = Rbplot.subplots
    s = ax.scatter(times, vals)
    assert s.aggregated?
    svg = fig.to_svg
    assert_includes svg, "<image"
    assert_match(/2024|Jan|Feb|Mar/, svg)
  end

  def test_log_axes_aggregate_and_drop_non_positive_values
    r = Random.new(4)
    xs = Array.new(60_000) { 10**(r.rand * 4) }
    ys = xs.map { |x| x * (0.5 + r.rand) }
    ys[0] = -1.0
    ys[1] = 0.0
    fig, ax = Rbplot.subplots
    ax.set_xscale(:log)
    ax.set_yscale(:log)
    ax.scatter(xs, ys)
    assert_includes fig.to_svg, "<image"
    assert density_png_pixels(fig)
  end

  def test_symlog_axes_fall_back_to_the_generic_binning
    xs, ys = blob(60_000)
    fig, ax = Rbplot.subplots
    ax.set_yscale(:symlog)
    ax.scatter(xs, ys.map { |y| y - 4 })
    assert_includes fig.to_svg, "<image"
  end

  def test_density_colour_options_render
    xs, ys = blob(60_000)
    [{}, { cmap: :inferno }, { alpha: 0.05 }, { c: xs }, { c: xs, alpha: 0.2 }, { marker: :dot }].each do |opts|
      fig, ax = Rbplot.subplots
      ax.scatter(xs, ys, **opts)
      assert_includes fig.to_svg, "<image", opts.inspect
      assert density_png_pixels(fig)
    end
  end

  def test_million_point_outputs_are_bounded
    n = 1_000_000
    xs = Array.new(n) { |i| i.to_f }
    ys = xs.map { |x| Math.sin(x / 1e4) }
    fig, ax = Rbplot.subplots
    ax.scatter(xs, ys)
    assert_operator fig.to_svg.bytesize, :<, 150_000
    assert_operator fig.to_png.bytesize, :<, 150_000
    fig, ax = Rbplot.subplots
    ax.plot(xs, ys)
    svg = fig.to_svg
    assert_operator svg.bytesize, :<, 150_000
    assert_equal [:minmax, 1000], ax.series.first.downsampling_plan(500)
  end

  def test_envelope_lines_keep_spikes
    n = 200_000
    xs = Array.new(n) { |i| i.to_f }
    ys = Array.new(n) { |i| Math.sin(i / 3000.0) }
    ys[123_457] = 50.0
    ys[7] = -50.0
    line = Rbplot::Artist::Line2D.new(xs, ys, color: "#000")
    kind, buckets = line.downsampling_plan(400)
    assert_equal :minmax, kind
    assert_equal 800, buckets
    dx, dy = Rbplot::Data.downsample_minmax(xs, ys, buckets: buckets)
    assert_operator dx.length, :<=, buckets * 4
    assert_includes dy, 50.0
    assert_includes dy, -50.0
  end

  def test_fast_minmax_buckets_match_the_reference
    r = Random.new(8)
    ys = Array.new(9_000) { |i| (i % 101).zero? ? Float::NAN : (r.rand * 100).round(1) }
    ys[0] = Float::NAN
    ints = Array.new(9_000) { r.rand(50) }
    [ys, ints].each do |col|
      xs = (0...col.length).to_a
      assert_equal reference_minmax(xs, col, 700), Rbplot::Data.minmax_buckets_fast(xs, col, col.length, 700)
    end
  end

  def reference_minmax(xs, ys, buckets)
    n = xs.length
    size = n.to_f / buckets
    out_x = []
    out_y = []
    buckets.times do |b|
      lo = (b * size).floor
      hi = [((b + 1) * size).floor, n].min - 1
      next if hi < lo

      min_i = max_i = lo
      (lo..hi).each do |i|
        y = ys[i]
        next unless y.finite?

        min_i = i if !ys[min_i].finite? || y < ys[min_i]
        max_i = i if !ys[max_i].finite? || y > ys[max_i]
      end
      [lo, hi, min_i, max_i].uniq.sort.each do |i|
        out_x << xs[i]
        out_y << ys[i]
      end
    end
    [out_x, out_y]
  end

  # LTTB used to drop the global min or max in about a third of noisy spiky series.
  def test_lttb_keeps_global_extrema_property
    100.times do |seed|
      r = Random.new(seed)
      n = 2_000 + r.rand(6_000)
      xs = Array.new(n) { |i| i.to_f }
      ys = Array.new(n) do |i|
        Math.sin(i / 200.0) + r.rand * 0.4 + (r.rand < 0.003 ? (r.rand - 0.5) * 30 : 0.0)
      end
      ys[r.rand(n)] = Float::NAN if seed.odd?
      finite = ys.select(&:finite?)
      [50, 300, 1_000].each do |t|
        dx, dy = Rbplot::Data.downsample_lttb(xs, ys, threshold: t)
        assert_includes dy, finite.min, "seed #{seed} t #{t} lost the minimum"
        assert_includes dy, finite.max, "seed #{seed} t #{t} lost the maximum"
        assert_operator dy.length, :<=, t + 2
        assert_equal dx.sort, dx, "x order is kept"
        _, my = Rbplot::Data.downsample_minmax(xs, ys, buckets: t / 4)
        assert_includes my, finite.min
        assert_includes my, finite.max
      end
    end
  end

  def test_dense_summary_matches_the_general_statistics
    r = Random.new(21)
    xs = Array.new(5_000) { r.rand * 100 }
    ys = xs.map { |x| x * 0.3 + (r.rand < 0.01 ? 60 : r.rand * 5) }
    dense = Rbplot::Data.dense_xy_summary(xs, ys)
    # A trailing nil pair sends series_stats down its general path, over the same points.
    general = Rbplot::Native.disable { Rbplot::Agent::Describe.series_stats(xs + [nil], ys + [nil]) }
    assert_equal general, dense
    light = Rbplot::Data.dense_xy_summary(xs, ys, median: false)
    assert_nil light[:median]
    assert_equal general[:outliers], light[:outliers]
    assert_nil Rbplot::Data.dense_xy_summary(xs, ys.dup.tap { |a| a[3] = Float::NAN })
  end

  def test_numo_input_takes_the_fast_path
    begin
      require "numo/narray"
    rescue LoadError
      skip "numo-narray not installed"
    end
    x = Numo::DFloat.new(60_000).seq
    y = Numo::NMath.sin(x / 1000.0)
    fig, ax = Rbplot.subplots
    s = ax.scatter(x, y)
    assert s.aggregated?
    assert_equal 60_000, s.x.length
    assert_includes fig.to_svg, "<image"
  end

  def test_polars_frame_columns_are_read_directly
    begin
      require "polars-df"
    rescue LoadError
      skip "polars-df not installed"
    end
    df = Polars::DataFrame.new({ "a" => [1.0, 2.0, 3.0], "b" => [4.0, nil, 6.0] })
    assert Rbplot::Data.columnar_frame?(df)
    assert_equal({ a: [1.0, 2.0, 3.0], b: [4.0, nil, 6.0] }, Rbplot::Data.extract_columns(df, :a, :b))
  end
end
