# frozen_string_literal: true

require "delegate"

module Rbplot
  module Backends
    # Draws a theme's design language on top of any backend: outlines, hard offset shadows,
    # hatching, glow, hand-drawn wobble, paper textures and frames. It wraps the real
    # renderer and changes only how data marks are drawn, so SVG, PNG, PDF, HTML and the
    # terminal all get the same look without each backend knowing about styles.
    #
    # Theme effects (all optional):
    #   outline:  { color:, width: }          ink outline round bars, areas, wedges, markers
    #   shadow:   { dx:, dy:, color:, alpha: } hard offset shadow behind marks
    #   hatch:    { spacing:, angle:, color:, width:, alpha: } line fill over bars
    #   radius:   Float                        corner radius for bars
    #   glow:     { width:, alpha: }           neon halo under lines
    #   sketch:   { amplitude: }               hand-drawn wobble on lines and outlines
    #   texture:  :grain | :dots | :grid_paper | :scanlines | :halftone
    #   texture_color:, texture_alpha:
    #   frame:    { color:, width:, inset: }   a rule round the whole figure
    class Effects < SimpleDelegator
      def self.wrap(renderer, theme)
        fx = theme.respond_to?(:effects) ? theme.effects : nil
        return renderer if fx.nil? || fx.empty? || renderer.is_a?(SceneGraphBackend)

        new(renderer, fx, theme)
      end

      # Set by bars just before they draw: which side holds the value (:top, :bottom, :left, :right).
      attr_writer :bar_end

      def initialize(renderer, fx, theme)
        super(renderer)
        @fx = fx
        @theme = theme
        @in_series = false
        @in_legend = false
      end

      # Keeps `is_a?` checks in the drawing code working on the wrapped backend.
      def is_a?(klass) = super || __getobj__.is_a?(klass)
      alias kind_of? is_a?

      def begin_figure(width:, height:, **opts)
        __getobj__.begin_figure(width: width, height: height, **opts)
        @w = width.to_f
        @h = height.to_f
        draw_texture
      end

      def end_figure
        if (f = @fx[:frame])
          inset = f[:inset] || 6.0
          w = f[:width] || 2.0
          c = f[:color] || @theme.title_color
          x0 = inset
          y0 = inset
          x1 = @w - inset
          y1 = @h - inset
          [[x0, y0, x1, y0], [x1, y0, x1, y1], [x1, y1, x0, y1], [x0, y1, x0, y0]].each do |a, b, c2, d|
            __getobj__.draw_line(a, b, c2, d, stroke: c, stroke_width: w)
          end
        end
        __getobj__.end_figure
      end

      def with_series(**kw, &blk)
        prev = @in_series
        @in_series = true
        __getobj__.with_series(**kw, &blk)
      ensure
        @in_series = prev
      end

      def with_legend_item(**kw, &blk)
        prev = @in_legend
        @in_legend = true
        __getobj__.with_legend_item(**kw, &blk)
      ensure
        @in_legend = prev
      end

      def draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        return __getobj__.draw_rect(x, y, width, height, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha, rx: rx, tooltip: tooltip) unless mark?(fill) && width.abs >= 2 && height.abs >= 1

        bar_end = @bar_end
        @bar_end = nil
        rx = @fx[:radius].to_f if @fx.key?(:radius)
        rx = 0.0 if bar_end == :none
        rx = [rx, width.abs / 2.0, height.abs / 2.0].min
        if bar_end && bar_end != :none && rx > 0.5 && !@fx[:sketch]
          # Round the value end only, so bars stay anchored square on their baseline.
          pts = rounded_end_points(x, y, width, height, rx, bar_end)
          if (s = shadow) && !@in_legend
            __getobj__.draw_polygon(pts.map { |px, py| [px + s[:dx], py + s[:dy]] }, fill: s[:color], alpha: s[:alpha])
          end
          st, sw = outline(stroke, stroke_width)
          __getobj__.draw_polygon(pts, fill: fill, stroke: st, stroke_width: sw, alpha: alpha)
          draw_hatch(x, y, width, height) if @fx[:hatch] && !@in_legend
          return
        end
        rx = [rx, width.abs / 4.0].min
        if (s = shadow) && !@in_legend
          __getobj__.draw_rect(x + s[:dx], y + s[:dy], width, height, fill: s[:color], alpha: s[:alpha], rx: rx)
        end
        st, sw = outline(stroke, stroke_width)
        if (sk = @fx[:sketch]) && !@in_legend
          # A wobbly hand-drawn box: filled polygon plus a second, slightly offset outline.
          pts = rect_points(x, y, width, height)
          __getobj__.draw_polygon(wobble(pts, sk[:amplitude] || 1.4, 1), fill: fill, stroke: st, stroke_width: sw, alpha: alpha)
          __getobj__.draw_polyline(wobble(pts + [pts.first], sk[:amplitude] || 1.4, 2), stroke: st || @theme.title_color, stroke_width: [sw, 1.0].max * 0.8, alpha: 0.7)
        elsif st && sw.to_f.positive? && rx > 0.5
          # Some backends stroke rectangles square even when the fill is rounded; drawing the
          # rounded outline as a polygon keeps fill and outline matched everywhere.
          __getobj__.draw_rect(x, y, width, height, fill: fill, alpha: alpha, rx: rx, tooltip: tooltip)
          pts = rounded_points(x, y, width, height, rx)
          __getobj__.draw_polyline(pts + [pts.first], stroke: st, stroke_width: sw)
        else
          __getobj__.draw_rect(x, y, width, height, fill: fill, stroke: st, stroke_width: sw, alpha: alpha, rx: rx, tooltip: tooltip)
        end
        draw_hatch(x, y, width, height) if @fx[:hatch] && !@in_legend
      end

      def draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return __getobj__.draw_polygon(points, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha) unless mark?(fill)

        if (s = shadow) && !@in_legend && alpha > 0.5
          __getobj__.draw_polygon(points.map { |px, py| [px + s[:dx], py + s[:dy]] }, fill: s[:color], alpha: s[:alpha])
        end
        st, sw = outline(stroke, stroke_width)
        pts = (sk = @fx[:sketch]) ? wobble(points, sk[:amplitude] || 1.4, 3) : points
        __getobj__.draw_polygon(pts, fill: fill, stroke: st, stroke_width: sw, alpha: alpha)
      end

      def draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill:, stroke: nil, stroke_width: 1.0, alpha: 1.0, tooltip: nil)
        if mark?(fill) && (s = shadow) && !@in_legend
          __getobj__.draw_wedge(cx + s[:dx], cy + s[:dy], inner_r, outer_r, start_deg, end_deg, fill: s[:color], alpha: s[:alpha])
        end
        st, sw = mark?(fill) ? outline(stroke, stroke_width) : [stroke, stroke_width]
        __getobj__.draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill: fill, stroke: st, stroke_width: sw, alpha: alpha, tooltip: tooltip)
      end

      def draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        return __getobj__.draw_polyline(points, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha) unless @in_series && !@in_legend

        if (g = @fx[:glow])
          [[g[:width] || 4.0, (g[:alpha] || 0.18) * 0.6], [(g[:width] || 4.0) / 2.0, g[:alpha] || 0.18]].each do |mult, a|
            __getobj__.draw_polyline(points, stroke: stroke, stroke_width: stroke_width * mult, alpha: a * alpha)
          end
        end
        if (s = shadow) && @fx[:shadow_lines]
          __getobj__.draw_polyline(points.map { |px, py| [px + s[:dx], py + s[:dy]] }, stroke: s[:color], stroke_width: stroke_width, alpha: s[:alpha])
        end
        if (sk = @fx[:sketch]) && points.length < 4000
          dense = densify(points, 14.0)
          __getobj__.draw_polyline(wobble(dense, sk[:amplitude] || 1.4, 4), stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha)
          __getobj__.draw_polyline(wobble(dense, (sk[:amplitude] || 1.4) * 0.8, 5), stroke: stroke, stroke_width: stroke_width * 0.5, alpha: alpha * 0.6)
        else
          __getobj__.draw_polyline(points, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha)
        end
      end

      def draw_marker(x, y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        if @in_series && !@in_legend && (s = shadow) && alpha > 0.5
          __getobj__.draw_marker(x + s[:dx] * 0.6, y + s[:dy] * 0.6, shape: shape, size: size, color: s[:color], alpha: s[:alpha])
        end
        if @in_series && (o = @fx[:outline])
          edgecolor = o[:color] || @theme.title_color
          edgewidth = [o[:width].to_f * 0.6, 0.8].max
        end
        __getobj__.draw_marker(x, y, shape: shape, size: size, color: color, edgecolor: edgecolor, edgewidth: edgewidth, alpha: alpha, tooltip: tooltip)
      end

      private

      def mark?(fill)
        @in_series && fill && fill != "none"
      end

      def shadow
        s = @fx[:shadow]
        return nil unless s

        { dx: (s[:dx] || 4.0).to_f, dy: (s[:dy] || 4.0).to_f, color: s[:color] || @theme.title_color, alpha: (s[:alpha] || 1.0).to_f }
      end

      def outline(stroke, stroke_width)
        o = @fx[:outline]
        return [stroke, stroke_width] unless o

        [o[:color] || @theme.title_color, (o[:width] || 1.5).to_f]
      end

      def draw_hatch(x, y, width, height)
        hz = @fx[:hatch]
        x0, x1 = [x, x + width].minmax
        y0, y1 = [y, y + height].minmax
        spacing = (hz[:spacing] || 6.0).to_f
        color = hz[:color] || @theme.title_color
        lw = (hz[:width] || 0.8).to_f
        a = (hz[:alpha] || 0.55).to_f
        # 45-degree lines y = -x + c clipped to the box.
        c = x0 + y0 + spacing
        while c < x1 + y1
          pts = [[c - y0, y0], [c - y1, y1], [x0, c - x0], [x1, c - x1]].select do |px, py|
            px.between?(x0 - 1e-6, x1 + 1e-6) && py.between?(y0 - 1e-6, y1 + 1e-6)
          end.uniq
          __getobj__.draw_line(pts[0][0], pts[0][1], pts[1][0], pts[1][1], stroke: color, stroke_width: lw, alpha: a) if pts.length >= 2
          c += spacing
        end
      end

      def rounded_end_points(x, y, w, h, r, side)
        x0, x1 = [x, x + w].minmax
        y0, y1 = [y, y + h].minmax
        arc = ->(cx, cy, start) { (0..6).map { |k| a = (start + k * 15) * Math::PI / 180; [cx + r * Math.cos(a), cy + r * Math.sin(a)] } }
        case side
        when :top then arc.call(x0 + r, y0 + r, 180) + arc.call(x1 - r, y0 + r, 270) + [[x1, y1], [x0, y1]]
        when :bottom then [[x0, y0], [x1, y0]] + arc.call(x1 - r, y1 - r, 0) + arc.call(x0 + r, y1 - r, 90)
        when :right then [[x0, y0]] + arc.call(x1 - r, y0 + r, 270) + arc.call(x1 - r, y1 - r, 0) + [[x0, y1]]
        else arc.call(x0 + r, y1 - r, 90) + arc.call(x0 + r, y0 + r, 180) + [[x1, y0], [x1, y1]]
        end
      end

      def rounded_points(x, y, w, h, r)
        x0, x1 = [x, x + w].minmax
        y0, y1 = [y, y + h].minmax
        corners = [[x1 - r, y0 + r, -90], [x1 - r, y1 - r, 0], [x0 + r, y1 - r, 90], [x0 + r, y0 + r, 180]]
        corners.flat_map do |cx, cy, start|
          (0..6).map { |k| a = (start + k * 15) * Math::PI / 180; [cx + r * Math.cos(a), cy + r * Math.sin(a)] }
        end
      end

      def rect_points(x, y, w, h)
        x0, x1 = [x, x + w].minmax
        y0, y1 = [y, y + h].minmax
        [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]
      end

      # Deterministic jitter: the same chart wobbles the same way every render.
      def wobble(points, amp, salt)
        points.each_with_index.map do |(px, py), i|
          n1 = Math.sin(px * 12.9898 + py * 78.233 + i * 3.1 + salt * 17.0) * 43_758.5453
          n2 = Math.sin(px * 39.3468 + py * 11.135 + i * 1.7 + salt * 23.0) * 24_634.6345
          [px + (n1 - n1.floor - 0.5) * 2 * amp, py + (n2 - n2.floor - 0.5) * 2 * amp]
        end
      end

      def densify(points, step)
        out = []
        points.each_cons(2) do |(ax, ay), (bx, by)|
          d = Math.hypot(bx - ax, by - ay)
          n = [(d / step).ceil, 1].max
          n.times { |k| out << [ax + (bx - ax) * k / n, ay + (by - ay) * k / n] }
        end
        out << points.last if points.last
        out
      end

      def draw_texture
        kind = @fx[:texture]
        return unless kind

        color = @fx[:texture_color] || @theme.text_color
        a = (@fx[:texture_alpha] || 0.12).to_f
        case kind
        when :grain
          rng = Random.new(7)
          (@w * @h / 1400).to_i.times do
            __getobj__.draw_circle(rng.rand * @w, rng.rand * @h, 0.55 + rng.rand * 0.5, fill: color, alpha: a)
          end
        when :dots, :halftone
          step = kind == :dots ? 16.0 : 9.0
          y = step / 2
          row = 0
          while y < @h
            x = step / 2 + (row.odd? && kind == :halftone ? step / 2 : 0)
            while x < @w
              r = kind == :halftone ? 0.5 + 1.1 * (y / @h) : 1.2
              __getobj__.draw_circle(x, y, r, fill: color, alpha: a)
              x += step
            end
            y += step
            row += 1
          end
        when :grid_paper
          [[20.0, a * 0.6, 0.5], [100.0, a, 0.9]].each do |step, alpha, lw|
            x = 0.0
            while x <= @w
              __getobj__.draw_line(x, 0, x, @h, stroke: color, stroke_width: lw, alpha: alpha)
              x += step
            end
            y = 0.0
            while y <= @h
              __getobj__.draw_line(0, y, @w, y, stroke: color, stroke_width: lw, alpha: alpha)
              y += step
            end
          end
        when :scanlines
          y = 0.0
          while y < @h
            __getobj__.draw_line(0, y, @w, y, stroke: color, stroke_width: 1.0, alpha: a)
            y += 3.0
          end
        end
      end
    end
  end
end
