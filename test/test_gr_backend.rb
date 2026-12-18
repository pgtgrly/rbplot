# frozen_string_literal: true

require_relative "test_helper"

class TestGrBackend < Minitest::Test
  # Minimal mock GR module verifying exact draw commands emitted by GrBackend.
  class MockGR
    attr_reader :calls

    def initialize
      @calls = []
    end

    %i[
      savestate restorestate setviewport setwindow setclip settransparency
      setlinecolorind setlinewidth setlinetype polyline
      setmarkercolorind setmarkersize setmarkertype polymarker
      setfillintstyle setfillcolorind fillrect drawrect fillarea
      settextcolorind setcharheight settextalign setcharup text
      drawarrow beginprint endprint updatews clearws
    ].each do |meth|
      define_method(meth) do |*args|
        @calls << [meth, args]
        true
      end
    end

    def inqcolorfromrgb(r, g, b)
      @calls << [:inqcolorfromrgb, [r, g, b]]
      ((r * 255).round << 16) | ((g * 255).round << 8) | (b * 255).round
    end
  end

  def test_fluent_figure_and_subplot_aliases
    fig = Rbplot::Figure.new
    fig.subplot!(2, 2, 1)
    fig.title "Top Left"
    fig.line! [1, 2, 3, 4, 5], [10, 20, 30, 40, 50], marker_size: 1
    fig.scatter! [2, 4, 16], [10, 20, -40]

    fig.subplot!(2, 2, 2)
    fig.title = "Top Right"
    fig.text_font = :bookman_light_italic
    fig.bar! [0, 24, -12, 48], bar_color: :orange, bar_gap: 1

    fig.subplot!(2, 1, 2)
    fig.clear!
    fig.stacked_bar! [[12, 4, 53], [4, 34, 8]], bar_colors: %i[black red]

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Top Left"
    assert_includes svg, "Top Right"

    fig.clear_figure!
    fig.line! [1, 2, 3], [3, 2, 1], line_color: :red, line_type: :dashed
    assert_valid_svg(fig.to_svg)
  end

  def test_gr_backend_renders_through_unified_contract
    mock_gr = MockGR.new
    fig, ax = Rbplot.subplots(1, 1, figsize: [640, 400])
    ax.title = "GR Backend Test"
    ax.plot([1, 2, 3], [10, 20, 15], "o-")
    ax.bar([1, 2, 3], [5, 12, 8])

    backend = Rbplot::Backends::GrBackend.new(fig, gr_module: mock_gr)
    backend.save("output.png") { fig.render_to(backend) }

    names = mock_gr.calls.map(&:first)
    assert_equal :beginprint, names.first
    assert_equal :endprint, names.last
    assert_includes names, :savestate
    assert_includes names, :restorestate
    assert_includes names, :setviewport
    assert_includes names, :setwindow
    assert_includes names, :polyline
    assert_includes names, :polymarker
    assert_includes names, :fillrect
    assert_includes names, :text
  end
end
