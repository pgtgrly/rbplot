# frozen_string_literal: true

require_relative "base"
require_relative "../color"
require_relative "../errors"

module Rbplot
  module Backends
    # Pluggable GR Framework backend implementing the unified Rbplot renderer contract.
    # Integrates seamlessly with the optional `gr` gem (`::GR` module) when installed.
    class GrBackend < Base
      GR_MARKER_MAP = {
        dot: 1,
        plus: 2,
        asterisk: 3,
        circle: 4,
        diagonal_cross: 5,
        solid_circle: -1,
        triangle_up: -2,
        solid_tri_up: -3,
        triangle_down: -4,
        solid_tri_down: -5,
        square: -6,
        solid_square: -7,
        diamond: -12,
        solid_diamond: -13,
        star: -14,
        solid_star: -15,
        solid_tri_right: -17,
        solid_tri_left: -18
      }.freeze

      def initialize(figure, gr_module: nil)
        super(figure)
        @gr = gr_module || resolve_gr_module!
        @width = 720.0
        @height = 450.0
      end

      def begin_figure(width:, height:, background:, **_opts)
        @width = width.to_f
        @height = height.to_f
        @gr.savestate if @gr.respond_to?(:savestate)
        @gr.setviewport(0.0, 1.0, 0.0, 1.0)
        @gr.setwindow(0.0, @width, 0.0, @height)

        if background && background != "none" && background != "transparent"
          draw_rect(0.0, 0.0, @width, @height, fill: background)
        end
      end

      def end_figure
        @gr.restorestate if @gr.respond_to?(:restorestate)
      end

      def with_clip(_x, _y, _width, _height)
        @gr.setclip(1) if @gr.respond_to?(:setclip)
        yield
      end

      def draw_line(x1, y1, x2, y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        apply_line_style(stroke, stroke_width, dasharray, alpha)
        @gr.polyline([x1.to_f, x2.to_f], [flip_y(y1), flip_y(y2)])
      end

      def draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        return if points.length < 2

        apply_line_style(stroke, stroke_width, dasharray, alpha)
        xs = points.map { |p| p[0].to_f }
        ys = points.map { |p| flip_y(p[1]) }
        @gr.polyline(xs, ys)
      end

      def draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return if points.length < 3

        xs = points.map { |p| p[0].to_f }
        ys = points.map { |p| flip_y(p[1]) }
        if fill && fill != "none"
          @gr.settransparency(alpha.to_f) if @gr.respond_to?(:settransparency)
          @gr.setfillintstyle(1)
          @gr.setfillcolorind(gr_color(fill))
          @gr.fillarea(xs, ys)
        end
        if stroke && stroke_width > 0
          apply_line_style(stroke, stroke_width, nil, alpha)
          @gr.polyline(xs + [xs.first], ys + [ys.first])
        end
      end

      def draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        _ = rx
        _ = tooltip
        x0 = x.to_f
        x1 = x.to_f + width.to_f
        y0 = flip_y(y.to_f + height.to_f)
        y1 = flip_y(y.to_f)

        if fill && fill != "none" && !fill.start_with?("url(")
          @gr.settransparency(alpha.to_f) if @gr.respond_to?(:settransparency)
          @gr.setfillintstyle(1)
          @gr.setfillcolorind(gr_color(fill))
          @gr.fillrect(x0, x1, y0, y1)
        end

        if stroke && stroke_width > 0
          apply_line_style(stroke, stroke_width, nil, alpha)
          @gr.drawrect(x0, x1, y0, y1) if @gr.respond_to?(:drawrect)
        end
      end

      def draw_gradient_rect(x, y, width, height, stops:, stroke: nil, stroke_width: 0.7)
        bands = [stops.length * 4, 24].max
        band_h = height.to_f / bands
        bands.times do |i|
          frac = i.to_f / (bands - 1)
          # Interpolate nearest stop color
          idx = (frac * (stops.length - 1)).round.clamp(0, stops.length - 1)
          draw_rect(x, y + i * band_h, width, band_h + 0.5, fill: stops[idx][1])
        end
        draw_rect(x, y, width, height, fill: nil, stroke: stroke, stroke_width: stroke_width) if stroke
      end

      def draw_marker(x, y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        _ = edgecolor
        _ = edgewidth
        _ = tooltip
        @gr.settransparency(alpha.to_f) if @gr.respond_to?(:settransparency)
        @gr.setmarkercolorind(gr_color(color))
        @gr.setmarkersize([size.to_f / 4.0, 0.5].max)
        @gr.setmarkertype(GR_MARKER_MAP[shape] || -1)
        @gr.polymarker([x.to_f], [flip_y(y)])
      end

      def draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill:, stroke: nil, stroke_width: 1.0, alpha: 1.0, tooltip: nil)
        _ = tooltip
        steps = [((start_deg - end_deg).abs / 4.0).ceil, 6].max
        outer_pts = (0..steps).map do |i|
          deg = start_deg + (end_deg - start_deg) * (i.to_f / steps)
          rad = deg * Math::PI / 180.0
          [cx + Math.cos(rad) * outer_r, cy - Math.sin(rad) * outer_r]
        end
        pts = if inner_r > 0.5
                inner_pts = (0..steps).map do |i|
                  deg = end_deg + (start_deg - end_deg) * (i.to_f / steps)
                  rad = deg * Math::PI / 180.0
                  [cx + Math.cos(rad) * inner_r, cy - Math.sin(rad) * inner_r]
                end
                outer_pts + inner_pts
              else
                [[cx, cy]] + outer_pts
              end
        draw_polygon(pts, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha)
      end

      def draw_arrow(x1, y1, x2, y2, color:, stroke_width: 1.3, alpha: 1.0)
        apply_line_style(color, stroke_width, nil, alpha)
        if @gr.respond_to?(:drawarrow)
          @gr.drawarrow(x1.to_f, flip_y(y1), x2.to_f, flip_y(y2))
        else
          draw_line(x1, y1, x2, y2, stroke: color, stroke_width: stroke_width, alpha: alpha)
        end
      end

      def draw_text(x, y, text, color:, size: 12.0, weight: 400, anchor: :start, baseline: :auto,
                    rotate: 0.0, family: nil, alpha: 1.0, tabular_nums: false, letter_spacing: nil)
        _ = weight
        _ = family
        _ = tabular_nums
        _ = letter_spacing
        rendered = defined?(MathText) ? MathText.to_unicode(text) : text.to_s
        @gr.settransparency(alpha.to_f) if @gr.respond_to?(:settransparency)
        @gr.settextcolorind(gr_color(color)) if @gr.respond_to?(:settextcolorind)
        @gr.setcharheight(size.to_f / @height) if @gr.respond_to?(:setcharheight)
        h_align = case anchor
                  when :middle then 2
                  when :end then 3
                  else 1
                  end
        v_align = baseline == :central ? 3 : 0
        @gr.settextalign(h_align, v_align) if @gr.respond_to?(:settextalign)
        if @gr.respond_to?(:setcharup)
          rad = -rotate.to_f * Math::PI / 180.0
          @gr.setcharup(-Math.sin(rad), Math.cos(rad))
        end
        @gr.text(x.to_f / @width, flip_y(y) / @height, rendered)
      end

      def save(path)
        @gr.beginprint(path.to_s)
        yield if block_given?
        @gr.endprint
        path
      end

      def view
        yield if block_given?
        @gr.updatews
        @gr.clearws
      end

      private

      def flip_y(py)
        @height - py.to_f
      end

      def apply_line_style(color, width, dasharray, alpha)
        @gr.settransparency(alpha.to_f) if @gr.respond_to?(:settransparency)
        @gr.setlinecolorind(gr_color(color))
        @gr.setlinewidth(width.to_f)
        ltype = if dasharray.nil?
                  1
                elsif dasharray == "2,3"
                  3
                elsif dasharray == "6,3,2,3"
                  4
                else
                  2
                end
        @gr.setlinetype(ltype)
      end

      def gr_color(color)
        r, g, b = Color.hex_to_rgb_float(color)
        @gr.inqcolorfromrgb(r, g, b)
      end

      def resolve_gr_module!
        return ::GR if defined?(::GR) && ::GR.respond_to?(:polyline)

        begin
          require "gr"
          return ::GR if defined?(::GR) && ::GR.respond_to?(:polyline)
        rescue LoadError
          # Optional native backend not installed
        end

        raise BackendUnavailableError,
              "GR backend requires the optional `gr` gem (`gem \"gr\"`). " \
              "Use the default pure-Ruby `:svg`, `:pdf`, `:png`, `:html`, or `:terminal` backends for zero-dependency rendering."
      end
    end

    register(:gr, GrBackend)
  end
end
