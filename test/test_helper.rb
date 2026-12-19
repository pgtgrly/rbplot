# frozen_string_literal: true

require "zlib"

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
# The extension gems (rbplot-maps, rbplot-admin) live in gems/*/lib.
Dir[File.expand_path("../gems/*/lib", __dir__)].each { |dir| $LOAD_PATH.unshift(dir) }

require "minitest/autorun"
require "rexml/document"
require "tmpdir"
require "date"
require "rbplot"

# Decompressed content stream of the first page of a PDF, found through the page's /Contents.
module PdfTestHelpers
  def pdf_page_ops(pdf)
    page = pdf[%r{/Type /Page .*?/Contents (\d+) 0 R}m, 1]
    obj = pdf.index("\n#{page} 0 obj\n") + "\n#{page} 0 obj\n".bytesize
    len = pdf.byteslice(obj, 200)[%r{/Length (\d+)}, 1].to_i
    start = pdf.index("stream\n", obj) + "stream\n".bytesize
    Zlib::Inflate.inflate(pdf.byteslice(start, len))
  end
end

module SvgTestHelpers
  # Parses SVG as strict XML and asserts basic well-formedness.
  def assert_valid_svg(svg)
    assert_kind_of String, svg
    assert_includes svg, "<svg "
    assert_includes svg, "</svg>"
    doc = REXML::Document.new(svg)
    assert_equal "svg", doc.root.name
    assert_equal "http://www.w3.org/2000/svg", doc.root.attributes["xmlns"]
    doc
  end
end

Minitest::Test.include(SvgTestHelpers)
Minitest::Test.include(PdfTestHelpers)
