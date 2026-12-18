# frozen_string_literal: true

require "minitest/autorun"
require "zlib"
require "rbplot"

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
    assert pdf.include?("/XObject << /Im1".b), "image not in page resources"
    content = pdf[/4 0 obj\n<< \/Length (\d+) \/Filter \/FlateDecode >>\nstream\n/n]
    refute_nil content, "content stream object not found"
    start = pdf.index(content) + content.bytesize
    ops = Zlib::Inflate.inflate(pdf.byteslice(start, Regexp.last_match(1).to_i))
    assert_includes ops, "/Im1 Do", "content stream must paint the image"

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
end
