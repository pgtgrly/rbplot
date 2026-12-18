# frozen_string_literal: true

require "minitest/autorun"
require "zlib"
require "rbplot"

class TestRailsAndReports < Minitest::Test
  def figure(values = [3, 5, 4])
    fig, ax = Rbplot.subplots(figsize: [6, 3])
    ax.title = "Orders"
    ax.bar(%w[Mon Tue Wed], values)
    fig
  end

  def test_cache_key_is_stable_and_content_sensitive
    assert_equal figure.cache_key, figure.cache_key
    refute_equal figure.cache_key, figure([3, 5, 9]).cache_key
    assert_match(%r{\Arbplot/#{Regexp.escape(Rbplot::VERSION)}/\h{32}\z}, figure.cache_key)
  end

  def test_with_theme_rebuilds_in_another_theme
    dark = figure.with_theme(:dark)
    assert_equal :dark, dark.theme.name
    assert_includes dark.to_svg, Rbplot::Theme.resolve(:dark).figure_facecolor
  end

  def pdf_pages(pdf)
    pdf[%r{/Type /Pages /Kids \[[^\]]*\] /Count (\d+)}, 1].to_i
  end

  def assert_valid_xref(pdf)
    xref_at = pdf[/startxref\n(\d+)/, 1].to_i
    entries = pdf.byteslice(xref_at, pdf.bytesize - xref_at).scan(/^(\d{10}) 00000 n $/).flatten.map(&:to_i)
    entries.each_with_index do |off, i|
      assert pdf.byteslice(off, 20).start_with?("#{i + 1} 0 obj".b), "xref entry #{i + 1} is wrong"
    end
  end

  def test_report_paginates_and_embeds_vector_figures
    report = Rbplot.report(title: "Quarterly review", subtitle: "Draft", author: "Finance") do |r|
      r.heading("Summary")
      r.text("Revenue grew. " * 300)
      r.figure(figure, caption: "Figure 1")
      r.table([["Region", "MRR"], ["EU", 1_200_000], ["US", 2_400_000]])
      r.page_break
      r.heading("Appendix")
    end
    pdf = report.to_pdf
    assert pdf.start_with?("%PDF-1.4".b)
    assert_operator pdf_pages(pdf), :>=, 3
    assert_valid_xref(pdf)
    assert_includes pdf, "/Title (Quarterly review)".b
    texts = pdf.scan(%r{stream\n(.*?)\nendstream}m).flatten.filter_map do |s|
      Zlib::Inflate.inflate(s)
    rescue Zlib::Error
      nil
    end.join
    assert_includes texts, "(Orders) Tj"
    assert_includes texts, "(1.2M) Tj"
    assert_match(%r{\(1 / \d\) Tj}, texts)
  end

  def test_report_embeds_rasterized_layers
    fig, ax = Rbplot.subplots
    r = Random.new(1)
    ax.scatter(Array.new(6000) { r.rand }, Array.new(6000) { r.rand })
    pdf = Rbplot.report { |rep| rep.figure(fig) }.to_pdf
    assert_includes pdf, "/SMask".b
    assert_valid_xref(pdf)
  end

  FakeAttachment = Struct.new(:url)

  class FakeAttachments < Hash
    def inline
      self
    end

    def []=(name, data)
      super(name, FakeAttachment.new("cid:#{name}@local#{data.bytesize.positive? ? '' : 'x'}"))
    end
  end

  class FakeMailer
    include Rbplot::Rails::Mailer
    include Rbplot::Rails::MailerViewHelpers

    def attachments
      @attachments ||= FakeAttachments.new
    end
  end

  def test_mailer_attaches_light_and_dark_variants
    mailer = FakeMailer.new
    mailer.attach_rbplot(figure, name: "orders")
    assert_equal %w[orders.png orders-dark.png], mailer.attachments.keys
    html = mailer.rbplot_mail_picture("orders", alt: "Orders by day")
    assert_includes html, 'media="(prefers-color-scheme: dark)"'
    assert_includes html, 'src="cid:orders.png@local"'
    assert_includes html, 'alt="Orders by day"'
  end

  def test_chart_rendering_for_components
    html = Rbplot::Rails::ChartRendering.html_for(interactive: true, link: "g") { |_fig, ax| ax.plot([1, 2, 3]) }
    assert_includes html, 'data-rbplot-link="g"'
    spec_html = Rbplot::Rails::ChartRendering.html_for(spec: { "series" => [{ "type" => "bar", "x" => %w[a], "y" => [1] }] })
    assert_includes spec_html, "<svg"
  end

  def test_prawn_bridge_passes_a_png
    calls = []
    pdf = Object.new
    pdf.define_singleton_method(:image) { |io, **opts| calls << [io.read(8), opts] }
    Rbplot::Prawn.image(pdf, figure, width: 300)
    assert_equal ["\x89PNG\r\n\x1A\n".b, { width: 300 }], calls.first
  end

  def test_offset_time_zone_drives_date_axis
    fig, ax = Rbplot.subplots
    ax.time_zone = "+05:30"
    ax.plot([Time.utc(2025, 3, 1), Time.utc(2025, 3, 8)], [1, 2])
    ticks = ax.compute_ticks(:x, ax.compute_limits(:x))
    ticks.each { |t| assert_equal 0, Time.at(t).getlocal("+05:30").hour }
    assert_includes fig.to_svg, "Mar"
  end
end
