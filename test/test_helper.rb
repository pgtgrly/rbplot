# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

require "minitest/autorun"
require "rexml/document"
require "tmpdir"
require "date"
require "rbplot"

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
