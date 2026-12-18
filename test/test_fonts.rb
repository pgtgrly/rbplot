# frozen_string_literal: true

require_relative "test_helper"
require "zlib"

# TrueType parsing, HarfBuzz shaping and the PNG/PDF paths for complex scripts, plus the PDF
# writer's tagged, PDF/A, PDF/UA and CMYK output. Font tests skip when no suitable system font
# is installed (CI installs fonts-freefont-ttf and fonts-liberation).
class TestFonts < Minitest::Test
  HINDI = "क्षेत्रवार बिक्री"

  def setup
    Rbplot::Fonts::Shaper.enable!
  end

  def devanagari_font
    font = Rbplot::Fonts.font_for("क")
    skip "no Devanagari TrueType font installed" unless font
    font
  end

  def latin_font
    font = Rbplot::Fonts.latin_font
    skip "no TrueType font installed" unless font
    font
  end

  def streams(pdf)
    pdf.scan(/stream\n(.*?)\nendstream/m).map do |(data)|
      Zlib::Inflate.inflate(data)
    rescue Zlib::Error
      data
    end
  end

  def bar_figure(labels = %w[उत्तर दक्षिण पूर्व], title: "क्षेत्रवार बिक्री (₹ करोड़)")
    fig = Rbplot.figure(width: 480, height: 300)
    ax = fig.add_subplot
    ax.bar(labels, [120, 95, 140].first(labels.length))
    ax.title = title
    fig
  end

  # --- TrueType ----------------------------------------------------------------

  def test_parses_metrics_cmap_and_outlines
    font = latin_font
    assert_operator font.units_per_em, :>=, 1000
    gid = font.glyph_id("o")
    assert_operator gid, :>, 0
    assert_operator font.advance(gid), :>, 0
    assert_equal 2, font.polygons(gid).length, "an o has an outer and an inner contour"
    assert_equal 0, font.glyph_id("\u{10FFFD}")
    assert font.covers?("Hello")
  end

  def test_subset_keeps_glyph_ids_and_drops_other_outlines
    font = latin_font
    a = font.glyph_id("A")
    b = font.glyph_id("B")
    sub = Rbplot::Fonts::TrueType.new(font.subset([a]))
    assert_equal font.num_glyphs, sub.num_glyphs
    assert_equal font.polygons(a).length, sub.contours(a).length
    assert_empty sub.contours(b)
    assert_operator sub.data.bytesize, :<, font.data.bytesize / 2
  end

  def test_collection_faces_load
    path = Rbplot::Fonts.send(:system_index).values.find { |p| p.downcase.end_with?(".ttc") }
    skip "no .ttc font installed" unless path
    font = Rbplot::Fonts::TrueType.load(path)
    assert_operator font.num_glyphs, :>, 0
  rescue Rbplot::InvalidDataError => e
    skip "collection is not TrueType-outlined: #{e.message}"
  end

  def test_rejects_non_fonts_and_missing_files
    assert_raises(Rbplot::InvalidDataError) { Rbplot::Fonts::TrueType.new("\x00\x01\x00\x00\x00\x00".b + ("\x00" * 64)) }
    assert_raises(ArgumentError) { Rbplot.register_font("Nope", "/no/such/font.ttf") }
  end

  def test_registered_fonts_come_first
    font = latin_font
    Rbplot.register_font("Test Sans", font.path)
    assert_equal font.path, Rbplot::Fonts.chain.first.path
  ensure
    Rbplot::Fonts.reset!
  end

  # --- shaping -----------------------------------------------------------------

  def test_harfbuzz_reorders_matras_and_forms_conjuncts
    skip "HarfBuzz not installed" unless Rbplot::Fonts::Shaper.available?
    font = devanagari_font
    glyphs = Rbplot::Fonts.layout("हिन्दी", size: 12, font: font).glyphs
    assert_equal font.glyph_id("ि"), glyphs.first.gid, "the i-matra is drawn before its consonant"
    assert_operator glyphs.length, :<, "हिन्दी".chars.length, "न्द becomes one conjunct glyph"
    assert(glyphs.all? { |g| !g.text.empty? }, "every glyph knows the text it came from")
  end

  def test_fallback_without_harfbuzz_places_characters_and_warns_once
    font = devanagari_font
    Rbplot::Fonts::Shaper.disable!
    Rbplot::Fonts.instance_variable_set(:@layout_cache, {})
    Rbplot::Fonts.instance_variable_get(:@warned).delete(:no_harfbuzz)
    _, err = capture_io do
      2.times { Rbplot::Fonts.layout("हिन्दी", size: 12, font: font) }
    end
    glyphs = Rbplot::Fonts.layout("हिन्दी", size: 12, font: font).glyphs
    assert_equal "हिन्दी".chars.length, glyphs.length
    assert_equal 1, err.scan("HarfBuzz").length
  ensure
    Rbplot::Fonts::Shaper.enable!
    Rbplot::Fonts.instance_variable_set(:@layout_cache, {})
  end

  def test_text_metrics_measure_shaped_text_and_leave_latin_alone
    devanagari_font
    assert_in_delta Rbplot::Fonts.layout(HINDI, size: 11).width, Rbplot::TextMetrics.width(HINDI, size: 11), 1e-9
    assert_in_delta 27.336, Rbplot::TextMetrics.width("Hello", size: 12), 1e-3
  end

  # --- PDF ---------------------------------------------------------------------

  def test_pdf_embeds_a_subset_type0_font_for_devanagari
    devanagari_font
    pdf = bar_figure.to_pdf
    assert_includes pdf, "/Subtype /Type0"
    assert_includes pdf, "/Subtype /CIDFontType2"
    assert_includes pdf, "/CIDToGIDMap /Identity"
    assert_match %r{/BaseFont /[A-P]{6}\+}, pdf
    body = streams(pdf).join("\n")
    assert_includes body, "beginbfchar"
    assert_includes body, "/ActualText <FEFF"
    assert_includes body, "/TT"
    refute_includes body, "(?????", "no question-mark fallback"
    assert pdf.start_with?("%PDF-1.4"), "plain output stays PDF 1.4"
  end

  def test_latin_pdf_is_unchanged_standard_fonts
    fig = Rbplot.figure
    fig.add_subplot.plot([1, 2, 3], [2, 1, 3])
    pdf = fig.to_pdf
    refute_includes pdf, "/Type0"
    assert_includes pdf, "/BaseFont /Helvetica"
  end

  def test_pdfa_embeds_every_font_and_writes_metadata
    latin_font
    pdf = bar_figure(%w[North South East], title: "Revenue by region").to_pdf(pdfa: true)
    assert pdf.start_with?("%PDF-1.7")
    refute_includes pdf, "/Subtype /Type1", "PDF/A cannot reference unembedded Standard 14 fonts"
    assert_includes pdf, "<pdfaid:part>2</pdfaid:part>"
    assert_includes pdf, "<pdfaid:conformance>B</pdfaid:conformance>"
    assert_includes pdf, "/S /GTS_PDFA1"
    assert_match %r{/ID \[<\h{32}> <\h{32}>\]}, pdf
    assert_includes pdf, "/MarkInfo << /Marked true >>"
    assert_match %r{/S /Figure .*?/Alt \(}m, pdf
    assert_includes pdf, "<dc:title><rdf:Alt><rdf:li xml:lang=\"x-default\">Revenue by region"
  end

  def test_pdfua_adds_its_identifier_and_extension_schema_inside_pdfa
    latin_font
    fig = bar_figure(%w[A B C], title: "T")
    ua = fig.to_pdf(pdfua: true)
    assert_includes ua, "<pdfuaid:part>1</pdfuaid:part>"
    refute_includes ua, "pdfaExtension"
    both = fig.to_pdf(pdfua: true, pdfa: true)
    assert_includes both, "pdfaExtension:schemas"
    assert_includes both, "/DisplayDocTitle true"
  end

  def test_srgb_profile_is_a_valid_icc_header
    icc = Rbplot::PdfWriter.srgb_profile
    assert_equal icc.bytesize, icc.unpack1("N")
    assert_equal "acsp", icc.byteslice(36, 4)
    assert_equal "mntrRGB XYZ ", icc.byteslice(12, 12)
    tags = icc.byteslice(128, 4).unpack1("N")
    sigs = (0...tags).map { |i| icc.byteslice(132 + 12 * i, 4) }
    assert_equal %w[desc cprt wtpt rXYZ gXYZ bXYZ rTRC gTRC bTRC], sigs
  end

  def test_cmyk_output_converts_colours_and_images
    fig = Rbplot.figure
    fig.add_subplot.plot([1, 2, 3], [2, 1, 3], color: "#ff0000")
    pdf = fig.to_pdf(color: :cmyk)
    body = streams(pdf).join("\n")
    refute_match(/\d rg\b/, body)
    assert_match(/0 1 1 0 K/, body, "pure red stroke becomes 0 1 1 0 K")
    assert_equal [0.0, 1.0, 1.0, 0.0], Rbplot::PdfWriter.rgb_to_cmyk(1.0, 0.0, 0.0)
    assert_equal [0.0, 0.0, 0.0, 1.0], Rbplot::PdfWriter.rgb_to_cmyk(0.0, 0.0, 0.0)
    assert_raises(ArgumentError) { fig.to_pdf(color: :cmyk, pdfa: true) }
    assert_raises(ArgumentError) { fig.to_pdf(color: :hsv) }
  end

  def test_tagged_report_structure_follows_reading_order
    fig = Rbplot.figure(width: 400, height: 240)
    fig.add_subplot.plot([1, 2, 3], [1, 3, 2])
    r = Rbplot.report(title: "Quarterly", tagged: true)
    r.text("Before the chart.")
    r.figure(fig, caption: "Caption")
    r.table([%w[Region Revenue], ["North", 10]])
    pdf = r.to_pdf
    kinds = pdf.scan(%r{/Type /StructElem /S /(\w+)}).flatten
    %w[Document H1 P Figure Table TR TH TD].each { |k| assert_includes kinds, k }
    doc = pdf[%r{/S /Document /P \d+ 0 R /K \[([^\]]*)\]}, 1]
    order = doc.scan(/(\d+) 0 R/).flatten.map { |id| pdf[/\n#{id} 0 obj\n<< \/Type \/StructElem \/S \/(\w+)/, 1] }
    assert_equal %w[H1 P Figure P Table], order
    body = streams(pdf).join("\n")
    assert_includes body, "/Artifact <</Type /Pagination>> BDC"
    mcids = body.scan(/MCID (\d+)/).flatten
    assert_equal mcids.uniq.length, mcids.length, "MCIDs are unique on a one-page report"
  end

  def test_report_paragraphs_continue_across_pages
    r = Rbplot.report(tagged: true, footer: false)
    r.text("word " * 4000)
    pdf = r.to_pdf
    assert_operator pdf.scan("/Type /Page ").length, :>, 1
    assert_operator pdf.scan(%r{/S /P\b}).length, :>=, 2, "the paragraph is reopened on each page"
  end

  def test_pdfa_report_embeds_fonts
    latin_font
    r = Rbplot.report(title: "Archive", pdfa: true)
    r.text("Kept for ten years.")
    pdf = r.to_pdf
    refute_includes pdf, "/Subtype /Type1"
    assert_includes pdf, "/FontFile2"
  end

  # --- PNG ---------------------------------------------------------------------

  def test_png_draws_devanagari_glyph_outlines
    devanagari_font
    png = Rbplot::Backends::PngBackend.new(Rbplot.figure(width: 300, height: 120))
    png.begin_figure(width: 300, height: 120, background: "#ffffff")
    png.draw_text(150, 70, "हिन्दी बिक्री", color: "#000000", size: 28, anchor: :middle)
    buf = png.rgba_buffer
    dark = 0
    (0...(buf.bytesize / 4)).each { |i| dark += 1 if buf.getbyte(i * 4) < 100 }
    assert_operator dark, :>, 400, "glyphs were filled"
    partial = (0...(buf.bytesize / 4)).count { |i| (40..215).cover?(buf.getbyte(i * 4)) }
    assert_operator partial, :>, 50, "edges are anti-aliased"
  end
end

# Hostile fonts built byte by byte (no real font data), for the parser's resource limits.
class TestHostileFonts < Minitest::Test
  def font_with(glyphs)
    glyf = +"".b
    offsets = []
    glyphs.each do |g|
      offsets << glyf.bytesize
      glyf << g << ("\x00".b * ((4 - g.bytesize % 4) % 4))
    end
    offsets << glyf.bytesize
    head = ("\x00".b * 54).tap do |h|
      h[18, 2] = [1000].pack("n")
      h[50, 2] = [1].pack("n") # long loca
    end
    hhea = ("\x00".b * 36).tap { |h| h[34, 2] = [glyphs.length].pack("n") }
    maxp = [0x00005000, glyphs.length].pack("Nn")
    hmtx = ([500, 0] * glyphs.length).pack("n*")
    tables = { "head" => head, "hhea" => hhea, "maxp" => maxp, "hmtx" => hmtx, "loca" => offsets.pack("N*"), "glyf" => glyf }
    Rbplot::Fonts::TrueType.new(Rbplot::Fonts::TrueType.allocate.send(:build_font, tables))
  end

  def simple_triangle
    [1, 0, 0, 10, 10].pack("s>5") + [2].pack("n") + [0].pack("n") + [1, 1, 1].pack("C3") + [0, 5, 10, 0, 10, 0].pack("s>6")
  end

  # A composite glyph made of `count` copies of glyph `gid`.
  def composite(gid, count)
    rec = [-1, 0, 0, 10, 10].pack("s>5")
    count.times { |i| rec << [(i < count - 1 ? 0x20 : 0) | 0x01, gid, 0, 0].pack("nns>s>") }
    rec
  end

  def test_exponential_composites_are_refused_quickly
    font = font_with(["".b, simple_triangle, composite(1, 60), composite(2, 60), composite(3, 60), composite(4, 60)])
    assert_equal 3, font.contours(1).first.length
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_raises(Rbplot::InvalidDataError) { font.polygons(5) } # 60^4 triangles
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2.0
  end

  def test_contour_ends_must_increase
    bad = [2, 0, 0, 10, 10].pack("s>5") + [5, 2].pack("n2") + [0].pack("n") + ([1] * 3).pack("C3") + ([0] * 6).pack("s>6")
    font = font_with(["".b, bad])
    assert_raises(Rbplot::InvalidDataError) { font.contours(1) }
  end

  def test_truncated_tables_are_rejected
    font = font_with(["".b, simple_triangle])
    data = font.data.dup
    assert_raises(Rbplot::InvalidDataError) { Rbplot::Fonts::TrueType.new(data.byteslice(0, 60)) }
    assert_raises(Rbplot::InvalidDataError) { Rbplot::Fonts::TrueType.new("\x00\x01\x00\x00".b + data.byteslice(4, 8).to_s) }
  end
end
