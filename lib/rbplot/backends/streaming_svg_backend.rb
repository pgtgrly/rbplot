# frozen_string_literal: true

require_relative "svg_backend"

module Rbplot
  module Backends
    # SVG written to an IO as it is drawn, so very large vector output never sits in memory
    # as one string:  File.open("big.svg", "w") { |f| fig.stream_svg(f) }
    #
    # Definitions (clip paths, gradients) are written where they occur, which SVG allows.
    # xlink attributes are declared up front.
    class StreamingSvgBackend < SvgBackend
      # Appends write through to the IO instead of collecting.
      class Sink
        attr_reader :length

        def initialize(io, &transform)
          @io = io
          @transform = transform
          @length = 0
        end

        def <<(fragment)
          @io.write("  ", @transform.call(fragment), "\n")
          @length += 1
          self
        end

        def concat(list)
          list.each { |f| self << f }
          self
        end

        def empty?
          @length.zero?
        end
      end

      attr_accessor :io

      def begin_figure(**opts)
        super
        raise ArgumentError, "StreamingSvgBackend needs an io" unless @io

        @uses_xlink = true
        @io.write(svg_open_tag, "\n")
        svg_head_lines.each { |l| @io.write(l, "\n") }
        adaptive = figure&.theme&.adaptive?
        prep = ->(f) { adaptive ? apply_adaptive_vars(f) : f }
        pending_elements = @elements
        pending_defs = @defs
        @defs = Sink.new(@io) { |f| "<defs>#{prep.call(f)}</defs>" }.concat(pending_defs)
        @elements = Sink.new(@io) { |f| prep.call(f) }.concat(pending_elements) # e.g. the background
      end

      def end_figure
        @io.write("</svg>\n")
        @io.flush if @io.respond_to?(:flush)
        @svg = nil
      end

      def to_svg
        raise InvalidStyleError, "A streamed SVG was written to its IO; there is no string to return"
      end
    end
  end
end
