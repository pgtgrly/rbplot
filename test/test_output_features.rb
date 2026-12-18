# frozen_string_literal: true

require_relative "test_helper"
require "stringio"
require "rexml/document"

class TestOutputFeatures < Minitest::Test
  def fig(colors = ["#d62728", "#2ca02c"])
    f, ax = Rbplot.subplots
    colors.each_with_index { |c, i| ax.plot([1, 2, 3], [i, i + 1, i], label: "s#{i}", color: c) }
    f
  end

  def test_simulation_recolors_svg_and_png
    sim = fig.simulate(:deuteranopia)
    svg = sim.to_svg
    refute_includes svg, "#d62728"
    assert_includes svg, Rbplot::Color.simulate_cvd("#d62728", :deuteranopia)
    png = sim.to_png
    assert png.start_with?("\x89PNG".b)
    grey = fig.simulate(:achromatopsia).to_svg.scan(/#(\h\h)(\h\h)(\h\h)/).uniq
    assert grey.all? { |r, g, b| r == g && g == b }, "achromatopsia is greyscale"
    assert_raises(Rbplot::InvalidStyleError) { fig.simulate(:nope) }
  end

  def test_contrast_report
    report = fig(["#d62728", "#2ca02c", "#eeeeee"]).contrast_report
    pale = report.checks.find { |c| c.color == "#eeeeee" }
    refute pale.passes?
    assert_includes report.failures, pale
    assert_equal [%w[s0 s1]], report.confusable[:deuteranopia].map { |a, b, _| [a, b] }
    assert_match(/FAIL/, report.to_markdown)
    refute report.passed?
    assert fig(["#1d4ed8", "#c2410c"]).contrast_report.confusable.values.all?(&:empty?)
  end

  def test_tokens_from_tailwind_css_and_json
    css = <<~CSS
      @theme { --color-brand-500: oklch(0.62 0.19 258); }
      :root { --background: 0 0% 100%; --foreground: 222.2 84% 4.9%; --border: 214.3 31.8% 91.4%;
              --chart-1: 12 76% 61%; --chart-2: 173 58% 39%; }
      .dark { --background: 222.2 84% 4.9%; --foreground: 210 40% 98%; }
    CSS
    light = Rbplot::Theme.from_tailwind(css)
    assert_equal "#ffffff", light.figure_facecolor
    assert_equal %w[#e76e50 #2a9d90], light.palette
    dark = Rbplot::Theme.from_css(css, dark: true)
    assert_equal "#020817", dark.figure_facecolor
    js = "module.exports = { theme: { extend: { colors: { primary: { DEFAULT: '#0f766e', 600: '#0d9488' } } } } }"
    assert_equal "#0f766e", Rbplot::Theme.from_tailwind(js).palette.first
    tokens = { "color" => { "base" => { "ink" => { "$type" => "color", "$value" => "#111827" } },
                            "foreground" => { "$type" => "color", "$value" => "{color.base.ink}" },
                            "primary" => { "$type" => "color", "$value" => "#7c3aed" } } }
    t = Rbplot::Theme.from_tokens(tokens, name: :tok_test)
    assert_equal "#111827", t.text_color
    assert_equal "#7c3aed", Rbplot::Theme.resolve(:tok_test).palette.first
    assert_raises(Rbplot::InvalidStyleError) { Rbplot::Theme.from_tokens({}) }
  end

  def test_streaming_svg_matches_buffered_output
    f, ax = Rbplot.subplots
    ax.plot((0..200).map { |i| i * 0.1 }, (0..200).map { |i| Math.sin(i * 0.1) }, label: "wave")
    ax.bar(%w[a b], [0.5, 0.8])
    io = StringIO.new
    f.stream_svg(io)
    streamed = io.string
    REXML::Document.new(streamed)
    elements = ->(svg) { svg.gsub(/rp[0-9a-f]{8}/, "rp").sub(' xmlns:xlink="http://www.w3.org/1999/xlink"', "").lines.map(&:strip).reject { |l| l.start_with?("<defs", "</defs", "<clipPath", "<linearGradient") || l.empty? } }
    strip_defs = ->(svg) { elements.call(svg.gsub(%r{<defs>.*?</defs>}m, "")) }
    assert_equal strip_defs.call(f.to_svg).sort, strip_defs.call(streamed).sort
    assert_raises(Rbplot::InvalidStyleError) do
      b = Rbplot::Backends::StreamingSvgBackend.new(f)
      b.io = StringIO.new
      f.render_to(b)
      b.to_svg
    end
  end

  def test_story_markup
    figs = [1, 2].map { |n| f, a = Rbplot.subplots; a.bar(%w[a b], [n, n + 1]); f }
    story = Rbplot.story(title: "Two steps") { |s| s.step("First <b>", figs[0]); s.step("Second", figs[1], note: "note") }
    html = story.to_html(nonce: "abc")
    assert_equal 2, html.scan('class="rps-step"').length
    assert_includes html, "First &lt;b&gt;"
    assert_includes html, %(<script nonce="abc">)
    assert_includes html, "prefers-reduced-motion"
    assert story.to_document.start_with?("<!DOCTYPE html>")
    assert_raises(Rbplot::InvalidDataError) { Rbplot.story.to_html }
  end

  def test_webgl_link_payload
    f, ax = Rbplot.subplots
    ax.scatter([1, 2, Float::NAN, 4], [1, 2, 3, 4])
    html = f.to_webgl_html(link: "rows")
    data = JSON.parse(html[/var P = (\{.*?\});\n/m, 1])
    assert_equal "rows", data["link"]
    assert_equal [0, 1, 3], data["layers"][0]["rows"].unpack1("m0").unpack("L<*"), "rows are source positions"
    refute JSON.parse(f.to_webgl_html[/var P = (\{.*?\});\n/m, 1])["layers"][0].key?("rows")
  end
end

# Small library changes made while building the documentation site.
class TestSiteDrivenFixes < Minitest::Test
  def test_bars_over_dates_use_a_date_axis
    fig, ax = Rbplot.subplots
    quarters = (0...8).map { |i| Date.new(2024, 4, 1) >> (i * 3) }
    bars = ax.bar(quarters, [1, 2, 3, 4, 5, 6, 7, 8])
    assert_kind_of Rbplot::Scale::DateTime, ax.xscale
    gap = 91 * 86_400
    assert_in_delta gap * 0.8, bars.width, gap * 0.05, "default width is 80% of the gap"
    ax.fiscal_year_start = 4
    svg = fig.to_svg
    assert_includes svg, "Q1 FY25"
    assert_includes svg, "leads with 1 Jan 2026", "the alt text names dates, not epoch seconds"
  end

  def test_plain_hash_design_tokens
    theme = Rbplot::Theme.from_tokens({ "background" => "#0e2240", "foreground" => "#eaf0f7", "chart-1" => "#ef6c24",
                                        "chart-2" => "#00a0d8" })
    assert_equal "#0e2240", theme.figure_facecolor
    assert_equal %w[#ef6c24 #00a0d8], theme.palette.first(2)
  end

  def test_stroke_font_covers_macrons
    vf = Rbplot::Backends::VectorFont
    assert_equal vf.glyph("o"), vf.glyph("ō")
    assert_equal vf.glyph("S"), vf.glyph("Š")
  end
end
