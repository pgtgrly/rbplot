# frozen_string_literal: true

module Rbplot
  # Charts straight from a data frame:
  #
  #   df.rbplot.line(x: "date", y: "mrr", color: "plan", title: "MRR")
  #   df.rbplot.hist(x: "latency_ms")
  #   df.rbplot.scatter(x: "height", y: "weight").to_svg
  #
  # Added to Polars::DataFrame and Daru::DataFrame if they are loaded before rbplot (Rails
  # apps get it at boot); after loading them later in a script, call Rbplot::FrameAccessor.install!.
  # Each method returns a Figure; the grammar does the grouping and aggregation.
  class FrameAccessor
    MARKS = { line: :line, area: :area, bar: :bar, barh: :barh, scatter: :scatter, hist: :hist, kde: :kde,
              box: :boxplot, violin: :violin, reg: :regplot, pie: :pie }.freeze
    GRAMMAR_OPTS = %i[title subtitle caption theme width height].freeze

    def initialize(frame)
      @frame = frame
    end

    MARKS.each do |name, mark|
      define_method(name) do |**opts|
        chart(mark, **opts)
      end
    end

    # chart(:line, x:, y:, color:, size:, facet:, aggregate:, title:, ...) with any grammar
    # channel; unknown keys go to the mark.
    def chart(mark, **opts)
      g_opts = opts.slice(*GRAMMAR_OPTS)
      channels = opts.slice(:x, :y, :color, :hue, :size, :label, :facet, :aggregate, :sort, :xformatter, :yformatter)
      mark_opts = opts.reject { |k, _| GRAMMAR_OPTS.include?(k) || channels.key?(k) }
      channels = channels.transform_values { |v| v.is_a?(Symbol) ? v.to_s : v }
      Rbplot.grammar(@frame, **g_opts).mark(mark, **mark_opts).encode(**channels).to_figure
    end

    module Hook
      def rbplot
        Rbplot::FrameAccessor.new(self)
      end
    end

    def self.install!
      [defined?(::Polars::DataFrame) && ::Polars::DataFrame, defined?(::Daru::DataFrame) && ::Daru::DataFrame].each do |klass|
        klass.include(Hook) if klass && !(klass < Hook)
      end
    end
  end
end

Rbplot::FrameAccessor.install!
