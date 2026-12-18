# frozen_string_literal: true

module Rbplot
  # Rich display in IRuby / Jupyter / VS Code notebooks.
  #
  # IRuby calls `to_iruby_mimebundle`; the frontend picks the richest type it can
  # show. Figures offer interactive HTML (hover, zoom, keyboard navigation), a
  # static SVG fallback, and plain-text alt text for terminals and screen readers.
  #
  #   Rbplot::Notebook.interactive = false  # static SVG only (e.g. for nbconvert to PDF)
  module Notebook
    class << self
      attr_writer :interactive

      def interactive
        @interactive.nil? ? true : @interactive
      end
    end

    # Mixed into Figure.
    module FigureDisplay
      def to_iruby_mimebundle(include: [])
        formats = {
          "image/svg+xml" => to_svg,
          "text/plain" => notebook_text
        }
        formats["text/html"] = to_interactive_html.to_s if Notebook.interactive
        formats.select! { |mime, _| include.include?(mime) } unless include.nil? || include.empty?
        [formats, {}]
      end

      private

      def notebook_text
        alt = describe.alt_text
        "#<Rbplot::Figure #{width.to_i}x#{height.to_i}> #{alt}".strip
      rescue StandardError
        "#<Rbplot::Figure #{width.to_i}x#{height.to_i}>"
      end
    end
  end

  class Figure
    include Notebook::FigureDisplay
  end

  class Grammar
    def to_iruby_mimebundle(include: [])
      to_figure.to_iruby_mimebundle(include: include)
    end
  end

  class Dashboard
    def to_iruby_mimebundle(include: [])
      formats = { "text/html" => to_html.to_s, "text/plain" => "#<Rbplot::Dashboard>" }
      formats.select! { |mime, _| include.include?(mime) } unless include.nil? || include.empty?
      [formats, {}]
    end
  end
end
