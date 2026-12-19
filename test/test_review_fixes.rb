# frozen_string_literal: true

require_relative "test_helper"
require "stringio"
require "zlib"

# Regressions for problems found in an outside review.
class TestReviewFixes < Minitest::Test
  def mcp(lines)
    out = StringIO.new
    Rbplot::MCP::Server.new(input: StringIO.new(lines.join("\n") + "\n"), output: out, err: StringIO.new).run
    out.string.lines.map { |l| JSON.parse(l) }
  end

  def test_mcp_answers_a_bad_line_with_a_parse_error_and_keeps_going
    replies = mcp(['{"jsonrpc":"2.0","id":1,"method":"ping"}', "not json {", '{"jsonrpc":"2.0","id":2,"method":"ping"}'])
    assert_equal 3, replies.length
    assert_equal(-32_700, replies[1]["error"]["code"])
    assert_nil replies[1]["id"]
    assert_equal 2, replies[2]["id"]
  end

  def test_mcp_batches_and_invalid_requests
    replies = mcp(['[{"jsonrpc":"2.0","id":7,"method":"ping"},{"jsonrpc":"2.0","method":"notifications/initialized"}]', "42", "[]"])
    assert_equal [7], replies[0].map { |r| r["id"] }
    assert_equal(-32_600, replies[1]["error"]["code"])
    assert_equal(-32_600, replies[2]["error"]["code"])
  end

  def test_mcp_only_echoes_protocol_versions_it_supports
    known = mcp(['{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}'])
    assert_equal "2025-06-18", known[0]["result"]["protocolVersion"]
    unknown = mcp(['{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1999-01-01"}}'])
    assert_equal Rbplot::MCP::Server::PROTOCOL_VERSION, unknown[0]["result"]["protocolVersion"]
  end

  def chart
    fig = Rbplot.figure(width: 320, height: 200)
    fig.gca.bar(%w[a b c], [3, 5, 4])
    fig
  end

  def test_png_is_pure_ruby_by_default
    refute Rbplot::Backends::PngBackend.new(chart).native
    old = ENV["PATH"]
    fake = Dir.mktmpdir
    File.write(File.join(fake, "rsvg-convert"), "#!/bin/sh\nprintf '\\211PNG\\r\\n\\032\\nFAKE'\n")
    File.chmod(0o755, File.join(fake, "rsvg-convert"))
    ENV["PATH"] = "#{fake}#{File::PATH_SEPARATOR}#{old}"
    png = chart.to_png
    refute_includes png, "FAKE", "rsvg-convert on PATH is not used unless asked for"
    assert_equal png, chart.to_png
    assert_includes chart.to_png(native: true), "FAKE", "native: true opts in"
  ensure
    ENV["PATH"] = old
  end

  def pixels(png)
    w, h = png.byteslice(16, 8).unpack("N2")
    data = +""
    pos = 8
    while pos < png.bytesize
      len = png.byteslice(pos, 4).unpack1("N")
      type = png.byteslice(pos + 4, 4)
      data << png.byteslice(pos + 8, len) if type == "IDAT"
      pos += 12 + len
    end
    raw = Zlib::Inflate.inflate(data)
    [w, h, ->(x, y) { raw.byteslice(y * (w * 4 + 1) + 1 + x * 4, 4).bytes }]
  end

  def test_transparent_png_keeps_marks_and_clears_the_background
    png = chart.to_png(transparent: true)
    w, h, px = pixels(png)
    assert_equal [320, 200], [w, h]
    assert_equal 0, px.call(1, 1)[3], "background is clear"
    opaque = (0...w).step(4).flat_map { |x| (0...h).step(4).map { |y| px.call(x, y)[3] } }.count { |a| a > 200 }
    assert_operator opaque, :>, 50, "bars and text stay visible"
    assert_equal png, chart.to_png(transparent: true)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "c.png")
      chart.save(path, transparent: true)
      assert_equal 0, pixels(File.binread(path))[2].call(1, 1)[3]
    end
  end

  def test_area_with_many_points_fills_quickly
    xs = (0...60_000).map(&:to_f)
    fig = Rbplot.figure(width: 600, height: 300)
    fig.gca.fill_between(xs, xs.map { |x| Math.sin(x / 300) * 10 + 20 }, 0, gradient: false)
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    fig.to_png
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - t, :<, 8.0
  end

  def test_histogram_never_drops_the_maximum
    300.times do |seed|
      r = Random.new(seed)
      v = Array.new(997) { r.rand * 10**r.rand(-3..6) + r.rand * 0.1 }
      s = Rbplot.figure.gca.hist(v, bins: 7 + seed % 40)
      assert_equal v.length, s.counts.sum, "seed #{seed}"
    end
  end

  def test_tiny_values_draw_real_bars
    fig = Rbplot.figure
    fig.gca.bar(%w[a b], [2e-27, 3e-27])
    assert_equal :passed, fig.verify[:bar_lengths_proportional].status
    assert_in_delta 3.2e-27, fig.scene_graph[:plot_areas][0][:ylim].max, 3e-28
  end

  def test_pdf_keeps_latin_1_symbols_in_standard_fonts
    fig = Rbplot.figure
    fig.gca.plot([1, 2], [1, 2])
    fig.gca.ylabel = "Temperature (\u00b0C) \u00b1 2\u00b5m"
    refute_includes fig.to_pdf, "(?C)"
    refute_includes fig.to_pdf, "?C)"
  end

  def test_no_hype_words_in_the_library_or_gemspec
    root = File.expand_path("..", __dir__)
    files = Dir[File.join(root, "{lib,exe}/**/*.rb")] + [File.join(root, "rbplot.gemspec"), File.join(root, "exe/rbplot")]
    offenders = files.select { |f| File.read(f, encoding: "UTF-8").match?(/\bSOTA\b|zero-hallucination|Matplotlib-grade|Seaborn-grade|AI-slop|arXiv:\d/) }
    assert_empty offenders.map { |f| f.delete_prefix("#{root}/") }
  end
end
