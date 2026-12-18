# frozen_string_literal: true

require "zlib"
require_relative "test_helper"

class TestBackends < Minitest::Test
  class DummyRailsView
    include Rbplot::Rails::Helpers
  end

  def sample_figure
    fig, ax = Rbplot.subplots(figsize: [6.4, 4.0])
    ax.title = "Quarterly ARR ($R^2 = 0.99$)"
    ax.subtitle = "Net recurring revenue, USD thousands"
    ax.area(%w[Q1 Q2 Q3 Q4], [120, 165, 218, 284], label: "Total ARR")
    ax.plot(%w[Q1 Q2 Q3 Q4], [80, 105, 140, 182], "o--", label: "Enterprise")
    ax.ylabel = "USD ($K)"
    fig.caption = "Source: Billing Ledger"
    fig
  end

  def test_all_backends_are_registered
    avail = Rbplot::Backends.available
    %i[svg pdf png html terminal scene_graph].each do |b|
      assert_includes avail, b
    end
  end

  def test_pdf_backend_generates_spec_compliant_pdf_1_4
    fig = sample_figure
    pdf = fig.to_pdf

    assert_equal Encoding::BINARY, pdf.encoding
    assert pdf.start_with?("%PDF-1.4\n".b), "PDF must begin with %PDF-1.4 header"
    assert_includes pdf, "/Filter /FlateDecode".b
    assert_includes pdf, "/BaseFont /Helvetica".b
    assert_includes pdf, "xref\n".b
    assert_includes pdf, "trailer\n".b
    assert pdf.end_with?("%%EOF\n".b), "PDF must end with %%EOF"

    # Verify xref byte offsets actually point to each `N 0 obj`
    xref_pos = pdf.index("xref\n".b)
    startxref = pdf[/startxref\n(\d+)\n%%EOF/m, 1].to_i
    assert_equal xref_pos, startxref

    xref_block = pdf[xref_pos..]
    entries = xref_block.scan(/^(\d{10}) 00000 n /)
    assert_operator entries.length, :>=, 10
    entries.each_with_index do |(off_str), idx|
      off = off_str.to_i
      assert pdf[off, 12].start_with?("#{idx + 1} 0 obj".b),
             "xref entry #{idx + 1} offset #{off} did not point to '#{idx + 1} 0 obj'"
    end

    # Save routing by .pdf extension
    Dir.mktmpdir do |dir|
      path = File.join(dir, "report.pdf")
      fig.save(path)
      assert File.binread(path).start_with?("%PDF-1.4".b)
    end
  end

  def test_pure_ruby_png_backend_generates_valid_rgba_png
    fig = sample_figure
    png = fig.to_png(native: false)

    assert_equal Encoding::BINARY, png.encoding
    assert png.start_with?("\x89PNG\r\n\x1A\n".b), "Invalid PNG signature"

    # Parse every PNG chunk & validate CRC32 checksums
    pos = 8
    chunks = {}
    while pos < png.bytesize
      len = png[pos, 4].unpack1("N")
      type = png[pos + 4, 4]
      data = png[pos + 8, len]
      crc = png[pos + 8 + len, 4].unpack1("N")
      expected_crc = Zlib.crc32(type + data)
      assert_equal expected_crc, crc, "PNG CRC32 mismatch on chunk #{type}"
      chunks[type] = data
      pos += 12 + len
    end

    assert chunks.key?("IHDR")
    assert chunks.key?("IDAT")
    assert chunks.key?("IEND")

    w, h, bit_depth, color_type = chunks["IHDR"].unpack("N2C2")
    assert_equal fig.width, w
    assert_equal fig.height, h
    assert_equal 8, bit_depth
    assert_equal 6, color_type # RGBA

    # Decompress IDAT & confirm canvas isn't blank (multiple distinct RGB colors drawn)
    raw = Zlib::Inflate.inflate(chunks["IDAT"])
    assert_equal h * (w * 4 + 1), raw.bytesize
    sample_pixels = (0...h).step(8).flat_map do |row|
      base = row * (w * 4 + 1) + 1
      (0...w).step(12).map { |col| raw[base + col * 4, 3] }
    end
    assert_operator sample_pixels.uniq.length, :>, 10, "PNG should contain drawn chart elements"

    # Data URI & .png save routing
    uri = fig.to_png_data_uri(native: false)
    assert uri.start_with?("data:image/png;base64,")

    Dir.mktmpdir do |dir|
      path = File.join(dir, "chart.png")
      fig.save(path)
      assert File.binread(path).start_with?("\x89PNG\r\n\x1A\n".b)
    end
  end

  def test_interactive_html_backend_is_self_contained_zero_cdn
    fig = sample_figure
    widget = fig.to_interactive_html

    assert_includes widget, 'class="rp-widget"'
    assert_includes widget, 'class="rp-series"'
    assert_includes widget, 'class="rp-legend-item"'
    assert_includes widget, "<script>"
    refute_match(%r{<script[^>]+src=["']https?://}, widget, "HTML widget must not depend on external CDNs")

    Dir.mktmpdir do |dir|
      path = File.join(dir, "interactive.html")
      fig.save(path)
      doc = File.read(path)
      assert_includes doc, "<!DOCTYPE html>"
      assert_includes doc, "Quarterly ARR"
    end
  end

  def test_terminal_braille_backend_color_and_monochrome
    fig = sample_figure
    colored = fig.to_terminal(cols: 72, rows: 18, color: true)
    plain = fig.to_terminal(cols: 72, rows: 18, color: false)

    assert_match(/[\u2800-\u28ff]/, colored, "Terminal output must include Unicode Braille patterns")
    assert_includes colored, "\e[38;2;", "Colored terminal output must include 24-bit ANSI Truecolor codes"
    assert_includes colored, "\e[0m"

    assert_match(/[\u2800-\u28ff]/, plain)
    refute_includes plain, "\e[", "Monochrome terminal output must strip ANSI escape codes"
    assert_includes plain, "Quarterly ARR"

    Dir.mktmpdir do |dir|
      path = File.join(dir, "preview.txt")
      fig.save(path)
      assert_match(/[\u2800-\u28ff]/, File.read(path, encoding: "UTF-8"))
    end
  end

  def test_new_rails_helpers_including_actionmailer_png_and_interactive
    view = DummyRailsView.new
    fig = sample_figure

    email_img = view.rbplot_email_image_tag(fig, alt: "Monthly Digest")
    assert_includes email_img, 'src="data:image/png;base64,'
    assert_includes email_img, 'alt="Monthly Digest"'

    interactive = view.rbplot_interactive_chart(width: 600, height: 340) do |_f, ax|
      ax.title = "Interactive Rails Chart"
      ax.plot([1, 2, 3], [10, 20, 35], label: "Signups")
    end
    assert_includes interactive, 'class="rp-widget"'
    assert_includes interactive, "Interactive Rails Chart"

    assert_includes view.rbplot_grouped_bar_chart({ "A" => [1, 2], "B" => [3, 4] }, categories: %w[X Y]), "<svg "
    assert_includes view.rbplot_heatmap_chart([[1, 2], [3, 4]]), "<svg "
    assert_includes view.rbplot_boxplot_chart({ "G1" => [1, 2, 3, 4, 5] }), "<svg "
    assert_includes view.rbplot_violin_chart({ "G1" => [1, 2, 2, 3, 4, 5, 6] }), "<svg "
    assert_includes view.rbplot_kde_chart([1, 2, 2, 3, 3, 3, 4, 5]), "<svg "
  end
end
