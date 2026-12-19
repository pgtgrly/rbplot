# frozen_string_literal: true

require "zlib"
require_relative "color"
require_relative "data"
require_relative "theme"
require_relative "ticker"
require_relative "backends/svg_backend"

module Rbplot
  # Minimalist, zero-chrome inline sparkline generator built for Rails admin tables,
  # KPI cards, and email digests. Renders directly via Rbplot's SVG backend.
  class Sparkline
    attr_reader :values, :width, :height, :color, :theme

    def initialize(values, width: 120, height: 30, color: nil, fill: true,
                   smooth: false, endpoint: true, stroke_width: 1.7,
                   theme: nil, accessible_title: nil)
      @values = Data.to_array(values).compact.map(&:to_f).select(&:finite?)
      raise InvalidDataError, "Sparkline requires at least 2 finite values" if @values.length < 2

      @width = width.to_f
      @height = height.to_f
      @theme = Theme.resolve(theme)
      @color = color ? Color.resolve(color) : @theme.color_at(0)
      @fill = fill
      @smooth = smooth
      @endpoint = endpoint
      @stroke_width = stroke_width.to_f
      @accessible_title = accessible_title
    end

    # Content-derived id prefix for the SVG backend, so the same sparkline gives the same bytes.
    def dom_seed
      Zlib.crc32([@values, @width, @height, @color, @fill, @smooth, @accessible_title].inspect).to_s(16)
    end

    def to_svg
      pad_x = 3.5
      pad_y = 4.0
      w = [@width - pad_x * 2, 4.0].max
      h = [@height - pad_y * 2, 4.0].max
      vmin, vmax = @values.minmax
      span = (vmax - vmin).abs < 1e-12 ? 1.0 : (vmax - vmin)
      n = @values.length

      data_pts = @values.each_with_index.map { |v, i| [i.to_f, v] }
      draw_pts = @smooth ? Data.monotone_spline(data_pts, samples_per_segment: 6) : data_pts
      px_pts = draw_pts.map do |x, y|
        px = pad_x + (x / (n - 1).to_f) * w
        py = pad_y + h - ((y - vmin) / span) * h
        [px, py]
      end

      svg = Backends::SvgBackend.new(self)
      title = @accessible_title || "Sparkline (#{Ticker.trim_float(@values.first, 2)} to #{Ticker.trim_float(@values.last, 2)})"
      svg.begin_figure(width: @width, height: @height, background: "none", responsive: false, accessible_title: title)

      if @fill
        poly = px_pts + [[px_pts.last[0], @height - 1.0], [px_pts.first[0], @height - 1.0]]
        svg.draw_area_gradient(poly, color: @color, top_alpha: 0.24, bottom_alpha: 0.0)
      end

      svg.draw_polyline(px_pts, stroke: @color, stroke_width: @stroke_width, alpha: 1.0)

      if @endpoint
        last_x, last_y = px_pts.last
        tip = "Latest: #{Ticker.trim_float(@values.last, 2)} (Min #{Ticker.trim_float(vmin, 2)}, Max #{Ticker.trim_float(vmax, 2)})"
        svg.draw_marker(last_x, last_y, shape: :solid_circle, size: 2.6, color: @color, tooltip: tip)
      end

      svg.end_figure
      svg.to_svg
    end

    def to_html(css_class: "rbplot-sparkline")
      html = %(<span class="#{css_class}" style="display:inline-block;vertical-align:middle;">#{to_svg}</span>)
      html.respond_to?(:html_safe) ? html.html_safe : html
    end
  end
end
