# frozen_string_literal: true

require "open3"
require "zlib"
require_relative "base"
require_relative "svg_backend"
require_relative "vector_font"
require_relative "../color"
require_relative "../mathtext"

module Rbplot
  module Backends
    # Zero-dependency pure-Ruby RGBA rasterizer & PNG encoder (stdlib `zlib` only).
    # Critical for Rails ActionMailer emails (Gmail & Outlook strip inline SVG),
    # Slack webhooks, OpenGraph previews, and headless CI image exports.
    #
    # Optionally delegates to `rsvg-convert` when installed and `native: :auto | true`;
    # otherwise renders 100% in pure Ruby with anti-aliased strokes, scanline polygon fill,
    # vertical alpha gradients, clipping, and crisp anti-aliased proportional vector typography.
    class PngBackend < Base
      PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b

      attr_accessor :native

      def initialize(figure, native: :auto)
        super(figure)
        @native = native
        @svg_delegate = nil
        @png = nil
        @buf = nil
        @clip_stack = []
      end

      def rgba_buffer
        @buf
      end

      def begin_figure(width:, height:, background:, **opts)
        @width = [width.to_i, 1].max
        @height = [height.to_i, 1].max
        @clip_stack = [[0, 0, @width - 1, @height - 1]]

        if use_native_rasterizer?
          @svg_delegate = SvgBackend.new(figure)
          @svg_delegate.begin_figure(width: @width, height: @height, background: background, **opts, responsive: false)
          return
        end

        @svg_delegate = nil
        bg = (background && background != "none" && background != "transparent") ? Color.hex_to_rgb(background) : [255, 255, 255]
        pixel = [bg[0], bg[1], bg[2], 255].pack("CCCC")
        @buf = pixel * (@width * @height)
      end

      def end_figure
        if @svg_delegate
          @svg_delegate.end_figure
          @png = rasterize_svg_native(@svg_delegate.to_svg)
        else
          @png = encode_png
        end
      end

      def to_png
        @png || "".b
      end

      def save(path)
        yield if block_given?
        File.binwrite(path, to_png)
        path
      end

      def view
        yield if block_given?
        to_png
      end

      def with_clip(x, y, width, height)
        if @svg_delegate
          @svg_delegate.with_clip(x, y, width, height) { yield }
          return
        end

        cur = @clip_stack.last
        nx0 = [cur[0], x.floor].max
        ny0 = [cur[1], y.floor].max
        nx1 = [cur[2], (x + width).ceil].min
        ny1 = [cur[3], (y + height).ceil].min
        @clip_stack.push([nx0, ny0, nx1, ny1])
        yield
      ensure
        @clip_stack.pop unless @svg_delegate
      end

      def draw_line(x1, y1, x2, y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        return @svg_delegate.draw_line(x1, y1, x2, y2, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha) if @svg_delegate
        return unless stroke && stroke != "none" && stroke_width > 0

        rgb = Color.hex_to_rgb(stroke)
        if dasharray && dasharray != :none
          draw_dashed_segment(x1.to_f, y1.to_f, x2.to_f, y2.to_f, rgb, stroke_width.to_f, dasharray, alpha.to_f)
        else
          draw_aa_segment(x1.to_f, y1.to_f, x2.to_f, y2.to_f, rgb, stroke_width.to_f, alpha.to_f)
        end
      end

      def draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        return @svg_delegate.draw_polyline(points, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha) if @svg_delegate
        return if points.length < 2 || !stroke || stroke == "none"

        rgb = Color.hex_to_rgb(stroke)
        if dasharray && dasharray != :none
          pattern = dasharray.to_s.split(",").map(&:to_f).select { |v| v > 0 }
          dash_state = pattern.empty? ? nil : { pattern: pattern, idx: 0, rem: pattern[0], draw_on: true }
        end

        points.each_cons(2) do |(x1, y1), (x2, y2)|
          if dash_state
            draw_dashed_segment_stateful(x1.to_f, y1.to_f, x2.to_f, y2.to_f, rgb, stroke_width.to_f, dash_state, alpha.to_f)
          else
            draw_aa_segment(x1.to_f, y1.to_f, x2.to_f, y2.to_f, rgb, stroke_width.to_f, alpha.to_f)
          end
        end
      end

      def draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return @svg_delegate.draw_polygon(points, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha) if @svg_delegate
        return if points.length < 3

        if fill && fill != "none"
          fill_polygon_scanline(points, Color.hex_to_rgb(fill), alpha.to_f)
        end
        if stroke && stroke != "none" && stroke_width > 0
          draw_polyline(points + [points.first], stroke: stroke, stroke_width: stroke_width, alpha: alpha)
        end
      end

      def draw_area_gradient(points, color:, top_alpha: 0.22, bottom_alpha: 0.02)
        return @svg_delegate.draw_area_gradient(points, color: color, top_alpha: top_alpha, bottom_alpha: bottom_alpha) if @svg_delegate
        return if points.length < 3

        rgb = Color.hex_to_rgb(color)
        ymin, ymax = points.map(&:last).minmax
        yspan = (ymax - ymin).abs < 1.0 ? 1.0 : (ymax - ymin)
        fill_polygon_scanline(points, rgb, top_alpha.to_f) do |y|
          frac = ((y - ymin) / yspan).clamp(0.0, 1.0)
          top_alpha + (bottom_alpha - top_alpha) * frac
        end
      end

      def draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        return @svg_delegate.draw_rect(x, y, width, height, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha, rx: rx, tooltip: tooltip) if @svg_delegate

        w = [width.to_f, 0.0].max
        h = [height.to_f, 0.0].max
        if fill && fill != "none" && !fill.to_s.start_with?("url(")
          rgb = Color.hex_to_rgb(fill)
          fill_rect_rgba(x.to_f, y.to_f, w, h, rgb, alpha.to_f, rx.to_f)
        end
        if stroke && stroke != "none" && stroke_width > 0
          x0 = x.to_f
          y0 = y.to_f
          draw_polyline([[x0, y0], [x0 + w, y0], [x0 + w, y0 + h], [x0, y0 + h], [x0, y0]],
                        stroke: stroke, stroke_width: stroke_width, alpha: alpha)
        end
      end

      def draw_gradient_rect(x, y, width, height, stops:, stroke: nil, stroke_width: 0.7)
        return @svg_delegate.draw_gradient_rect(x, y, width, height, stops: stops, stroke: stroke, stroke_width: stroke_width) if @svg_delegate

        clip = @clip_stack.last
        x0 = [x.floor, clip[0]].max
        x1 = [(x + width).floor, clip[2]].min
        y0 = [y.floor, clip[1]].max
        y1 = [(y + height).floor, clip[3]].min
        h = [height.to_f, 1.0].max

        (y0..y1).each do |py|
          frac = ((py - y) / h).clamp(0.0, 1.0)
          col = sample_stops(stops, frac)
          rgb = Color.hex_to_rgb(col)
          fill_span(py, x0, x1, rgb, 1.0)
        end
        draw_rect(x, y, width, height, fill: nil, stroke: stroke, stroke_width: stroke_width) if stroke
      end

      def draw_circle(cx, cy, r, fill: nil, stroke: nil, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        return @svg_delegate.draw_circle(cx, cy, r, fill: fill, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha) if @svg_delegate

        rad = r.to_f
        return if rad <= 0.0

        if fill && fill != "none"
          fill_circle_rgba(cx.to_f, cy.to_f, rad, Color.hex_to_rgb(fill), alpha.to_f)
        end
        if stroke && stroke != "none" && stroke_width > 0
          steps = [(rad * 0.9).ceil, 32].max.clamp(32, 180)
          pts = (0..steps).map do |i|
            a = 2.0 * Math::PI * i / steps
            [cx + Math.cos(a) * rad, cy + Math.sin(a) * rad]
          end
          draw_polyline(pts, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha)
        end
      end

      def draw_marker(x, y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        return @svg_delegate.draw_marker(x, y, shape: shape, size: size, color: color, edgecolor: edgecolor, edgewidth: edgewidth, alpha: alpha, tooltip: tooltip) if @svg_delegate

        r = size.to_f
        case shape
        when :dot
          draw_circle(x, y, [r * 0.45, 1.5].max, fill: color, alpha: alpha)
        when :circle
          draw_circle(x, y, r, fill: nil, stroke: color, stroke_width: [r * 0.35, 1.3].max, alpha: alpha)
        when :solid_circle
          draw_circle(x, y, r, fill: color, stroke: edgecolor, stroke_width: edgecolor ? edgewidth : 0, alpha: alpha)
        when :square, :solid_square
          draw_rect(x - r, y - r, r * 2, r * 2, fill: shape == :square ? nil : color,
                    stroke: shape == :square ? color : edgecolor, stroke_width: shape == :square ? 1.4 : edgewidth, alpha: alpha)
        when :triangle_up, :solid_tri_up
          pts = [[x, y - r * 1.15], [x - r, y + r * 0.85], [x + r, y + r * 0.85]]
          draw_polygon(pts, fill: shape == :triangle_up ? nil : color, stroke: shape == :triangle_up ? color : edgecolor,
                       stroke_width: shape == :triangle_up ? 1.4 : edgewidth, alpha: alpha)
        when :triangle_down, :solid_tri_down
          pts = [[x, y + r * 1.15], [x - r, y - r * 0.85], [x + r, y - r * 0.85]]
          draw_polygon(pts, fill: shape == :triangle_down ? nil : color, stroke: shape == :triangle_down ? color : edgecolor,
                       stroke_width: shape == :triangle_down ? 1.4 : edgewidth, alpha: alpha)
        when :diamond, :solid_diamond
          pts = [[x, y - r * 1.2], [x + r, y], [x, y + r * 1.2], [x - r, y]]
          draw_polygon(pts, fill: shape == :diamond ? nil : color, stroke: shape == :diamond ? color : edgecolor,
                       stroke_width: shape == :diamond ? 1.4 : edgewidth, alpha: alpha)
        when :plus
          draw_line(x - r, y, x + r, y, stroke: color, stroke_width: 1.5, alpha: alpha)
          draw_line(x, y - r, x, y + r, stroke: color, stroke_width: 1.5, alpha: alpha)
        when :diagonal_cross
          d = r * 0.85
          draw_line(x - d, y - d, x + d, y + d, stroke: color, stroke_width: 1.5, alpha: alpha)
          draw_line(x - d, y + d, x + d, y - d, stroke: color, stroke_width: 1.5, alpha: alpha)
        else
          draw_circle(x, y, r, fill: color, stroke: edgecolor, stroke_width: edgecolor ? edgewidth : 0, alpha: alpha)
        end
      end

      def draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill:, stroke: nil, stroke_width: 1.0, alpha: 1.0, tooltip: nil)
        return @svg_delegate.draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha, tooltip: tooltip) if @svg_delegate

        steps = [((start_deg - end_deg).abs / 3.0).ceil, 8].max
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
        return @svg_delegate.draw_arrow(x1, y1, x2, y2, color: color, stroke_width: stroke_width, alpha: alpha) if @svg_delegate

        dx = x2 - x1
        dy = y2 - y1
        len = Math.hypot(dx, dy)
        return if len < 1.0

        ux = dx / len
        uy = dy / len
        head = [len * 0.35, 7.5].min.clamp(4.0, 7.5)
        wing = head * 0.48
        draw_line(x1, y1, x2 - ux * (head * 0.72), y2 - uy * (head * 0.72),
                  stroke: color, stroke_width: stroke_width, alpha: alpha)
        lx = x2 - ux * head - uy * wing
        ly = y2 - uy * head + ux * wing
        rx = x2 - ux * head + uy * wing
        ry = y2 - uy * head - ux * wing
        draw_polygon([[x2, y2], [lx, ly], [rx, ry]], fill: color, stroke: nil, alpha: alpha)
      end

      def draw_text(x, y, text, color:, size: 12.0, weight: 400, anchor: :start, baseline: :auto,
                    rotate: 0.0, family: nil, alpha: 1.0, tabular_nums: false, letter_spacing: nil)
        if @svg_delegate
          return @svg_delegate.draw_text(
            x, y, text, color: color, size: size, weight: weight, anchor: anchor, baseline: baseline,
            rotate: rotate, family: family, alpha: alpha, tabular_nums: tabular_nums, letter_spacing: letter_spacing
          )
        end

        str = MathText.to_unicode(text)
        return if str.empty?

        rgb = Color.hex_to_rgb(color)
        sz = [size.to_f, 7.5].max
        scale = sz / 6.2
        bold = weight.to_i >= 600
        stroke_w = [sz * (bold ? 0.13 : 0.088), bold ? 1.25 : 0.92].max
        total_w = VectorFont.measure_width(str, sz)

        dx = case anchor.to_sym
             when :middle then -total_w * 0.5
             when :end then -total_w
             else 0.0
             end
        dy = baseline.to_sym == :central ? (-3.2 * scale) : (-5.8 * scale)
        rad = rotate.to_f * Math::PI / 180.0
        cos_r = Math.cos(rad)
        sin_r = Math.sin(rad)

        cursor_x = dx
        str.each_char do |ch|
          adv, strokes = VectorFont.glyph(ch)
          strokes.each do |poly|
            if poly.length == 1
              lx = cursor_x + poly[0][0] * scale
              ly = dy + poly[0][1] * scale
              px = x + lx * cos_r - ly * sin_r
              py = y + lx * sin_r + ly * cos_r
              fill_circle_rgba(px, py, stroke_w * 0.6, rgb, alpha.to_f)
              next
            end
            poly.each_cons(2) do |p0, p1|
              lx0 = cursor_x + p0[0] * scale
              ly0 = dy + p0[1] * scale
              lx1 = cursor_x + p1[0] * scale
              ly1 = dy + p1[1] * scale
              px0 = x + lx0 * cos_r - ly0 * sin_r
              py0 = y + lx0 * sin_r + ly0 * cos_r
              px1 = x + lx1 * cos_r - ly1 * sin_r
              py1 = y + lx1 * sin_r + ly1 * cos_r
              draw_aa_segment(px0, py0, px1, py1, rgb, stroke_w, alpha.to_f)
            end
          end
          cursor_x += adv * scale
        end
      end

      private

      def use_native_rasterizer?
        return false if @native == false
        return false unless defined?(@native_cmd) ? !@native_cmd.nil? : !(@native_cmd = find_native_rasterizer).nil?

        true
      end

      def find_native_rasterizer
        %w[rsvg-convert].find do |cmd|
          ENV["PATH"].to_s.split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, cmd)) }
        end
      end

      def rasterize_svg_native(svg_str)
        out, status = Open3.capture2("rsvg-convert", "-f", "png", "-w", @width.to_s, "-h", @height.to_s, stdin_data: svg_str)
        return out.b if status.success? && out.b.start_with?(PNG_SIGNATURE)

        # Fallback seamlessly to pure-Ruby rasterizer
        @native = false
        figure.render_to(self)
        @png
      end

      def blend_pixel(px, py, rgb, a)
        return if a <= 0.004

        clip = @clip_stack.last
        return if px < clip[0] || px > clip[2] || py < clip[1] || py > clip[3]

        idx = (py * @width + px) * 4
        if a >= 0.996
          @buf.setbyte(idx, rgb[0])
          @buf.setbyte(idx + 1, rgb[1])
          @buf.setbyte(idx + 2, rgb[2])
          @buf.setbyte(idx + 3, 255)
        else
          inv = 1.0 - a
          r = (@buf.getbyte(idx) * inv + rgb[0] * a).round.clamp(0, 255)
          g = (@buf.getbyte(idx + 1) * inv + rgb[1] * a).round.clamp(0, 255)
          b = (@buf.getbyte(idx + 2) * inv + rgb[2] * a).round.clamp(0, 255)
          @buf.setbyte(idx, r)
          @buf.setbyte(idx + 1, g)
          @buf.setbyte(idx + 2, b)
          @buf.setbyte(idx + 3, 255)
        end
      end

      def fill_span(py, x0, x1, rgb, a)
        clip = @clip_stack.last
        return if py < clip[1] || py > clip[3] || a <= 0.004

        sx0 = [x0, clip[0]].max
        sx1 = [x1, clip[2]].min
        return if sx0 > sx1

        if a >= 0.996
          row_chunk = [rgb[0], rgb[1], rgb[2], 255].pack("CCCC") * (sx1 - sx0 + 1)
          @buf[(py * @width + sx0) * 4, row_chunk.bytesize] = row_chunk
        else
          inv = 1.0 - a
          r_add = rgb[0] * a
          g_add = rgb[1] * a
          b_add = rgb[2] * a
          idx = (py * @width + sx0) * 4
          (sx1 - sx0 + 1).times do
            @buf.setbyte(idx, (@buf.getbyte(idx) * inv + r_add).round.clamp(0, 255))
            @buf.setbyte(idx + 1, (@buf.getbyte(idx + 1) * inv + g_add).round.clamp(0, 255))
            @buf.setbyte(idx + 2, (@buf.getbyte(idx + 2) * inv + b_add).round.clamp(0, 255))
            @buf.setbyte(idx + 3, 255)
            idx += 4
          end
        end
      end

      def fill_rect_rgba(x, y, w, h, rgb, alpha, rx)
        return if w <= 0 || h <= 0 || alpha <= 0.004

        y0 = y.floor
        y1 = (y + h).ceil - 1
        x0 = x.floor
        x1 = (x + w).ceil - 1
        r = [rx, w * 0.5, h * 0.5].min

        if r <= 0.5
          (y0..y1).each { |py| fill_span(py, x0, x1, rgb, alpha) }
        else
          (y0..y1).each do |py|
            dy_top = (y + r) - (py + 0.5)
            dy_bot = (py + 0.5) - (y + h - r)
            dy = dy_top > 0 ? dy_top : (dy_bot > 0 ? dy_bot : 0.0)
            if dy > 0
              inset = r - Math.sqrt([r * r - dy * dy, 0.0].max)
              fill_span(py, (x + inset).round, (x + w - inset).round - 1, rgb, alpha)
            else
              fill_span(py, x0, x1, rgb, alpha)
            end
          end
        end
      end

      def fill_circle_rgba(cx, cy, r, rgb, alpha)
        y0 = (cy - r).floor
        y1 = (cy + r).ceil
        r2 = r * r
        (y0..y1).each do |py|
          dy = py + 0.5 - cy
          next if dy * dy > r2

          dx = Math.sqrt(r2 - dy * dy)
          fill_span(py, (cx - dx).round, (cx + dx).round, rgb, alpha)
        end
      end

      def fill_polygon_scanline(points, rgb, alpha)
        ys = points.map(&:last)
        clip = @clip_stack.last
        y_start = [ys.min.floor, clip[1]].max
        y_end = [ys.max.ceil, clip[3]].min
        n = points.length

        (y_start..y_end).each do |py|
          sy = py + 0.5
          xs = []
          n.times do |i|
            x0, y0 = points[i]
            x1, y1 = points[(i + 1) % n]
            next if (y0 > sy && y1 > sy) || (y0 <= sy && y1 <= sy)

            t = (sy - y0) / (y1 - y0).to_f
            xs << (x0 + t * (x1 - x0))
          end
          next if xs.length < 2

          xs.sort!
          row_alpha = block_given? ? yield(sy) : alpha
          i = 0
          while i + 1 < xs.length
            fill_span(py, xs[i].round, xs[i + 1].round, rgb, row_alpha)
            i += 2
          end
        end
      end

      def draw_aa_segment(x1, y1, x2, y2, rgb, width, alpha)
        dx = x2 - x1
        dy = y2 - y1
        len2 = dx * dx + dy * dy
        half_w = [width * 0.5, 0.55].max
        pad = half_w + 1.2
        clip = @clip_stack.last
        bx0 = [([x1, x2].min - pad).floor, clip[0]].max
        bx1 = [([x1, x2].max + pad).ceil, clip[2]].min
        by0 = [([y1, y2].min - pad).floor, clip[1]].max
        by1 = [([y1, y2].max + pad).ceil, clip[3]].min
        return if bx0 > bx1 || by0 > by1

        if len2 < 1e-6
          fill_circle_rgba(x1, y1, half_w, rgb, alpha)
          return
        end

        inv_len2 = 1.0 / len2
        (by0..by1).each do |py|
          ppy = py + 0.5
          (bx0..bx1).each do |px|
            ppx = px + 0.5
            t = ((ppx - x1) * dx + (ppy - y1) * dy) * inv_len2
            t = t.clamp(0.0, 1.0)
            cx = x1 + t * dx
            cy = y1 + t * dy
            dist = Math.hypot(ppx - cx, ppy - cy)
            cov = (half_w + 0.5 - dist).clamp(0.0, 1.0)
            blend_pixel(px, py, rgb, alpha * cov) if cov > 0.01
          end
        end
      end

      def draw_dashed_segment(x1, y1, x2, y2, rgb, width, dasharray, alpha)
        pattern = dasharray.to_s.split(",").map(&:to_f).select { |v| v > 0 }
        return draw_aa_segment(x1, y1, x2, y2, rgb, width, alpha) if pattern.empty?

        state = { pattern: pattern, idx: 0, rem: pattern[0], draw_on: true }
        draw_dashed_segment_stateful(x1, y1, x2, y2, rgb, width, state, alpha)
      end

      def draw_dashed_segment_stateful(x1, y1, x2, y2, rgb, width, state, alpha)
        total = Math.hypot(x2 - x1, y2 - y1)
        return if total < 0.2

        ux = (x2 - x1) / total
        uy = (y2 - y1) / total
        pos = 0.0
        pattern = state[:pattern]
        while pos < total
          seg_len = [state[:rem], total - pos].min
          if state[:draw_on] && seg_len > 0.1
            draw_aa_segment(x1 + ux * pos, y1 + uy * pos,
                            x1 + ux * (pos + seg_len), y1 + uy * (pos + seg_len),
                            rgb, width, alpha)
          end
          pos += seg_len
          state[:rem] -= seg_len
          if state[:rem] <= 1e-6
            state[:idx] = (state[:idx] + 1) % pattern.length
            state[:rem] = pattern[state[:idx]]
            state[:draw_on] = !state[:draw_on]
          end
        end
      end

      def sample_stops(stops, frac)
        return stops.first[1] if frac <= stops.first[0]
        return stops.last[1] if frac >= stops.last[0]

        stops.each_cons(2) do |(o0, c0), (o1, c1)|
          if frac >= o0 && frac <= o1
            t = (o1 - o0).abs < 1e-9 ? 0.0 : (frac - o0) / (o1 - o0)
            return Color.blend(c0, c1, t)
          end
        end
        stops.last[1]
      end

      def encode_png
        ihdr = [@width, @height, 8, 6, 0, 0, 0].pack("N2C5")
        stride = @width * 4
        raw = String.new(capacity: @height * (stride + 1), encoding: Encoding::BINARY)
        @height.times do |row|
          raw << "\x00".b
          raw << @buf.byteslice(row * stride, stride)
        end
        idat = Zlib::Deflate.deflate(raw, Zlib::DEFAULT_COMPRESSION)

        PNG_SIGNATURE +
          png_chunk("IHDR", ihdr) +
          png_chunk("IDAT", idat) +
          png_chunk("IEND", "".b)
      end

      def png_chunk(type, data)
        body = type.b + data.b
        [data.bytesize].pack("N") + body + [Zlib.crc32(body)].pack("N")
      end
    end

    register(:png, PngBackend)
  end
end
