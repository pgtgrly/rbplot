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
    # Pure Ruby by default, so the same chart gives the same pixels on every machine. Pass
    # `native: true` (or :auto) to hand the work to `rsvg-convert` when it is installed;
    # otherwise renders 100% in pure Ruby with anti-aliased strokes, scanline polygon fill,
    # vertical alpha gradients, clipping, and crisp anti-aliased proportional vector typography.
    class PngBackend < Base
      PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b

      attr_accessor :native, :scale

      def initialize(figure, native: false, scale: 1.0)
        super(figure)
        @native = native
        @scale = scale.to_f.clamp(1.0, 4.0)
        @svg_delegate = nil
        @png = nil
        @buf = nil
        @clip_stack = []
      end

      def rgba_buffer
        @buf
      end

      def begin_figure(width:, height:, background:, **opts)
        @scale = (@scale || 1.0).to_f.clamp(1.0, 4.0)
        @logical_width = [width.to_i, 1].max
        @logical_height = [height.to_i, 1].max
        @width = [(@logical_width * @scale).round, 1].max
        @height = [(@logical_height * @scale).round, 1].max
        @clip_stack = [[0, 0, @width - 1, @height - 1]]

        if use_native_rasterizer?
          @svg_delegate = SvgBackend.new(figure)
          @svg_delegate.begin_figure(width: @logical_width, height: @logical_height, background: background, **opts, responsive: false)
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
        nx0 = [cur[0], (x * @scale).floor].max
        ny0 = [cur[1], (y * @scale).floor].max
        nx1 = [cur[2], ((x + width) * @scale).ceil].min
        ny1 = [cur[3], ((y + height) * @scale).ceil].min
        @clip_stack.push([nx0, ny0, nx1, ny1])
        yield
      ensure
        @clip_stack.pop unless @svg_delegate
      end

      def draw_line(x1, y1, x2, y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        return @svg_delegate.draw_line(x1, y1, x2, y2, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha) if @svg_delegate

        raw_draw_line(x1.to_f * @scale, y1.to_f * @scale, x2.to_f * @scale, y2.to_f * @scale,
                      stroke: stroke, stroke_width: stroke_width.to_f * @scale,
                      dasharray: scale_dasharray(dasharray), alpha: alpha.to_f)
      end

      def draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        return @svg_delegate.draw_polyline(points, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha) if @svg_delegate

        scaled_pts = points.map { |px, py| [px.to_f * @scale, py.to_f * @scale] }
        raw_draw_polyline(scaled_pts, stroke: stroke, stroke_width: stroke_width.to_f * @scale,
                          dasharray: scale_dasharray(dasharray), alpha: alpha.to_f)
      end

      def draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return @svg_delegate.draw_polygon(points, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha) if @svg_delegate

        scaled_pts = points.map { |px, py| [px.to_f * @scale, py.to_f * @scale] }
        raw_draw_polygon(scaled_pts, fill: fill, stroke: stroke, stroke_width: stroke_width.to_f * @scale, alpha: alpha.to_f)
      end

      def draw_area_gradient(points, color:, top_alpha: 0.22, bottom_alpha: 0.02)
        return @svg_delegate.draw_area_gradient(points, color: color, top_alpha: top_alpha, bottom_alpha: bottom_alpha) if @svg_delegate
        return if points.length < 3

        scaled_pts = points.map { |px, py| [px.to_f * @scale, py.to_f * @scale] }
        rgb = Color.hex_to_rgb(color)
        ymin, ymax = scaled_pts.map(&:last).minmax
        yspan = (ymax - ymin).abs < 1.0 ? 1.0 : (ymax - ymin)
        fill_polygon_scanline(scaled_pts, rgb, top_alpha.to_f) do |y|
          frac = ((y - ymin) / yspan).clamp(0.0, 1.0)
          top_alpha + (bottom_alpha - top_alpha) * frac
        end
      end

      def draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        return @svg_delegate.draw_rect(x, y, width, height, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha, rx: rx, tooltip: tooltip) if @svg_delegate

        raw_draw_rect(x.to_f * @scale, y.to_f * @scale, width.to_f * @scale, height.to_f * @scale,
                      fill: fill, stroke: stroke, stroke_width: stroke_width.to_f * @scale,
                      alpha: alpha.to_f, rx: rx.to_f * @scale)
      end

      def draw_gradient_rect(x, y, width, height, stops:, stroke: nil, stroke_width: 0.7)
        return @svg_delegate.draw_gradient_rect(x, y, width, height, stops: stops, stroke: stroke, stroke_width: stroke_width) if @svg_delegate

        sx = x.to_f * @scale
        sy = y.to_f * @scale
        sw = width.to_f * @scale
        sh = height.to_f * @scale
        clip = @clip_stack.last
        x0 = [sx.floor, clip[0]].max
        x1 = [(sx + sw).floor, clip[2]].min
        y0 = [sy.floor, clip[1]].max
        y1 = [(sy + sh).floor, clip[3]].min
        h = [sh, 1.0].max

        (y0..y1).each do |py|
          frac = ((py - sy) / h).clamp(0.0, 1.0)
          col = sample_stops(stops, frac)
          rgb = Color.hex_to_rgb(col)
          fill_span(py, x0, x1, rgb, 1.0)
        end
        raw_draw_rect(sx, sy, sw, sh, fill: nil, stroke: stroke, stroke_width: stroke_width.to_f * @scale) if stroke
      end

      def draw_circle(cx, cy, r, fill: nil, stroke: nil, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        return @svg_delegate.draw_circle(cx, cy, r, fill: fill, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha) if @svg_delegate

        raw_draw_circle(cx.to_f * @scale, cy.to_f * @scale, r.to_f * @scale,
                        fill: fill, stroke: stroke, stroke_width: stroke_width.to_f * @scale,
                        dasharray: scale_dasharray(dasharray), alpha: alpha.to_f)
      end

      def supports_images?
        true
      end

      def raster_scale
        @svg_delegate ? 2.0 : @scale
      end

      def density_scale
        @svg_delegate ? 1.0 : @scale
      end

      # Composites a Raster::Canvas (straight RGBA) over the target box.
      def draw_image(x, y, width, height, canvas)
        return @svg_delegate.draw_image(x, y, width, height, canvas) if @svg_delegate

        x0 = (x.to_f * @scale).round
        y0 = (y.to_f * @scale).round
        tw = [(width.to_f * @scale).round, 1].max
        th = [(height.to_f * @scale).round, 1].max
        src = canvas.to_rgba
        sw = canvas.width
        sh = canvas.height
        # blend_pixel, inlined (same arithmetic, no per-pixel Array): images can be
        # a whole plot area of pixels.
        clip = @clip_stack.last
        buf = @buf
        width = @width
        ty = 0
        while ty < th
          py = y0 + ty
          if py >= clip[1] && py <= clip[3]
            row = (ty * sh / th) * sw
            tx = 0
            while tx < tw
              px = x0 + tx
              si = (row + tx * sw / tw) * 4
              ab = src.getbyte(si + 3)
              if ab.positive? && px >= clip[0] && px <= clip[2]
                a = ab / 255.0
                if a > 0.004
                  idx = (py * width + px) * 4
                  if a >= 0.996
                    buf.setbyte(idx, src.getbyte(si))
                    buf.setbyte(idx + 1, src.getbyte(si + 1))
                    buf.setbyte(idx + 2, src.getbyte(si + 2))
                  else
                    inv = 1.0 - a
                    buf.setbyte(idx, (buf.getbyte(idx) * inv + src.getbyte(si) * a).round.clamp(0, 255))
                    buf.setbyte(idx + 1, (buf.getbyte(idx + 1) * inv + src.getbyte(si + 1) * a).round.clamp(0, 255))
                    buf.setbyte(idx + 2, (buf.getbyte(idx + 2) * inv + src.getbyte(si + 2) * a).round.clamp(0, 255))
                  end
                  buf.setbyte(idx + 3, 255)
                end
              end
              tx += 1
            end
          end
          ty += 1
        end
      end

      def draw_marker(x, y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        return @svg_delegate.draw_marker(x, y, shape: shape, size: size, color: color, edgecolor: edgecolor, edgewidth: edgewidth, alpha: alpha, tooltip: tooltip) if @svg_delegate

        sx = x.to_f * @scale
        sy = y.to_f * @scale
        r = size.to_f * @scale
        ew = edgewidth.to_f * @scale
        lw = 1.4 * @scale
        case shape
        when :dot
          raw_draw_circle(sx, sy, [r * 0.45, 1.5 * @scale].max, fill: color, alpha: alpha.to_f)
        when :circle
          raw_draw_circle(sx, sy, r, fill: nil, stroke: color, stroke_width: [r * 0.35, 1.3 * @scale].max, alpha: alpha.to_f)
        when :solid_circle
          raw_draw_circle(sx, sy, r, fill: color, stroke: edgecolor, stroke_width: edgecolor ? ew : 0, alpha: alpha.to_f)
        when :square, :solid_square
          raw_draw_rect(sx - r, sy - r, r * 2, r * 2, fill: shape == :square ? nil : color,
                        stroke: shape == :square ? color : edgecolor, stroke_width: shape == :square ? lw : ew, alpha: alpha.to_f)
        when :triangle_up, :solid_tri_up
          pts = [[sx, sy - r * 1.15], [sx - r, sy + r * 0.85], [sx + r, sy + r * 0.85]]
          raw_draw_polygon(pts, fill: shape == :triangle_up ? nil : color, stroke: shape == :triangle_up ? color : edgecolor,
                           stroke_width: shape == :triangle_up ? lw : ew, alpha: alpha.to_f)
        when :triangle_down, :solid_tri_down
          pts = [[sx, sy + r * 1.15], [sx - r, sy - r * 0.85], [sx + r, sy - r * 0.85]]
          raw_draw_polygon(pts, fill: shape == :triangle_down ? nil : color, stroke: shape == :triangle_down ? color : edgecolor,
                           stroke_width: shape == :triangle_down ? lw : ew, alpha: alpha.to_f)
        when :diamond, :solid_diamond
          pts = [[sx, sy - r * 1.2], [sx + r, sy], [sx, sy + r * 1.2], [sx - r, sy]]
          raw_draw_polygon(pts, fill: shape == :diamond ? nil : color, stroke: shape == :diamond ? color : edgecolor,
                           stroke_width: shape == :diamond ? lw : ew, alpha: alpha.to_f)
        when :plus
          raw_draw_line(sx - r, sy, sx + r, sy, stroke: color, stroke_width: 1.5 * @scale, alpha: alpha.to_f)
          raw_draw_line(sx, sy - r, sx, sy + r, stroke: color, stroke_width: 1.5 * @scale, alpha: alpha.to_f)
        when :diagonal_cross
          d = r * 0.85
          raw_draw_line(sx - d, sy - d, sx + d, sy + d, stroke: color, stroke_width: 1.5 * @scale, alpha: alpha.to_f)
          raw_draw_line(sx - d, sy + d, sx + d, sy - d, stroke: color, stroke_width: 1.5 * @scale, alpha: alpha.to_f)
        else
          raw_draw_circle(sx, sy, r, fill: color, stroke: edgecolor, stroke_width: edgecolor ? ew : 0, alpha: alpha.to_f)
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

        sx = x.to_f * @scale
        sy = y.to_f * @scale
        rgb = Color.hex_to_rgb(color)
        if Fonts.needed?(str) && Fonts.available? && Fonts.covers?(str, bold: weight.to_i >= 600)
          return draw_truetype_text(sx, sy, str, rgb, size.to_f * @scale, weight.to_i >= 600, anchor, baseline,
                                    rotate.to_f, alpha.to_f)
        end
        if family && (face = Fonts.for_family(family, bold: weight.to_i >= 600))
          # The theme's typeface (monospace, serif, condensed), squeezed to the width layout reserved.
          fit = TextMetrics.width(str, size: size.to_f, bold: weight.to_i >= 600) * @scale
          return draw_truetype_text(sx, sy, str, rgb, size.to_f * @scale, weight.to_i >= 600, anchor, baseline,
                                    rotate.to_f, alpha.to_f, font: face, fit_width: fit)
        end

        sz = [size.to_f, 7.5].max * @scale
        scale = sz / 6.2
        bold = weight.to_i >= 600
        stroke_w = [sz * (bold ? 0.13 : 0.088), (bold ? 1.25 : 0.92) * @scale].max
        total_w = VectorFont.measure_width(str, sz)
        # Layout measures text with Helvetica metrics (TextMetrics); condense the stroke
        # font where it runs wider so labels never outgrow the space reserved for them.
        target_w = TextMetrics.width(str, size: size.to_f, bold: bold) * @scale
        hscale = total_w > target_w * 1.02 && total_w.positive? ? target_w / total_w : 1.0
        total_w *= hscale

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
              lx = cursor_x + poly[0][0] * scale * hscale
              ly = dy + poly[0][1] * scale
              px = sx + lx * cos_r - ly * sin_r
              py = sy + lx * sin_r + ly * cos_r
              fill_circle_rgba(px, py, stroke_w * 0.6, rgb, alpha.to_f)
              next
            end
            poly.each_cons(2) do |p0, p1|
              lx0 = cursor_x + p0[0] * scale * hscale
              ly0 = dy + p0[1] * scale
              lx1 = cursor_x + p1[0] * scale * hscale
              ly1 = dy + p1[1] * scale
              px0 = sx + lx0 * cos_r - ly0 * sin_r
              py0 = sy + lx0 * sin_r + ly0 * cos_r
              px1 = sx + lx1 * cos_r - ly1 * sin_r
              py1 = sy + lx1 * sin_r + ly1 * cos_r
              draw_aa_segment(px0, py0, px1, py1, rgb, stroke_w, alpha.to_f)
            end
          end
          cursor_x += adv * scale * hscale
        end
      end

      private

      # Shaped TrueType text (Indic, Arabic, CJK...): glyph outlines filled with anti-aliasing.
      def draw_truetype_text(sx, sy, str, rgb, sz, bold, anchor, baseline, rotate, alpha, font: nil, fit_width: nil)
        layout = Fonts.layout(str, size: sz, bold: bold, font: font)
        hscale = fit_width && layout.width > fit_width * 1.02 && layout.width.positive? ? fit_width / layout.width : 1.0
        width = layout.width * hscale
        dx = case anchor.to_sym
             when :middle then -width * 0.5
             when :end then -width
             else 0.0
             end
        dy = baseline.to_sym == :central ? sz * 0.33 : 0.0
        rad = rotate * Math::PI / 180.0
        cos_r = Math.cos(rad)
        sin_r = Math.sin(rad)
        polys = []
        layout.glyphs.each do |g|
          k = sz / g.font.units_per_em
          g.font.polygons(g.gid).each do |poly|
            next if poly.length < 3

            polys << poly.map do |fx, fy|
              lx = dx + (g.x + fx * k) * hscale
              ly = dy - g.y - fy * k
              [sx + lx * cos_r - ly * sin_r, sy + lx * sin_r + ly * cos_r]
            end
          end
        end
        fill_nonzero_aa(polys, rgb, alpha)
      end

      # Fills polygons with the nonzero winding rule, 4 sub-scanlines per pixel row and exact
      # horizontal coverage, so overlapping glyph contours and holes come out right.
      def fill_nonzero_aa(polys, rgb, alpha)
        edges = []
        polys.each do |pts|
          n = pts.length
          n.times do |i|
            ax, ay = pts[i]
            bx, by = pts[(i + 1) % n]
            next if ay == by || !ax.finite? || !bx.finite?

            edges << (ay < by ? [ax, ay, bx, by, 1] : [bx, by, ax, ay, -1])
          end
        end
        return if edges.empty?

        clip = @clip_stack.last
        y0 = [edges.map { |e| e[1] }.min.floor, clip[1]].max
        y1 = [edges.map { |e| e[3] }.max.ceil - 1, clip[3]].min
        xs_all = edges.flat_map { |e| [e[0], e[2]] }
        x0 = [xs_all.min.floor, clip[0]].max
        x1 = [xs_all.max.ceil, clip[2]].min
        return if y0 > y1 || x0 > x1

        width = x1 - x0 + 1
        sub = 4
        # Active edge table: edges sorted by top y join the active list as the scanline
        # reaches them and leave once it passes their bottom, so each row only looks at the
        # edges that cross it (not every edge of a big map or area).
        edges.sort_by! { |e| e[1] }
        next_edge = 0
        active = []
        (y0..y1).each do |py|
          while next_edge < edges.length && edges[next_edge][1] < py + 1
            active << edges[next_edge]
            next_edge += 1
          end
          active.reject! { |e| e[3] <= py }
          row = active
          next if row.empty?

          cov = Array.new(width, 0.0)
          sub.times do |s|
            sy = py + (s + 0.5) / sub
            crossings = []
            row.each do |ex0, ey0, ex1, ey1, d|
              next if sy < ey0 || sy >= ey1

              crossings << [ex0 + (sy - ey0) * (ex1 - ex0) / (ey1 - ey0), d]
            end
            next if crossings.empty?

            crossings.sort_by!(&:first)
            wind = 0
            start = nil
            crossings.each do |cx, d|
              before = wind
              wind += d
              if before.zero? && !wind.zero?
                start = cx
              elsif !before.zero? && wind.zero?
                add_coverage(cov, start - x0, cx - x0, 1.0 / sub)
              end
            end
          end
          lo = row.map { |e| e[0] < e[2] ? e[0] : e[2] }.min.floor - x0
          hi = row.map { |e| e[0] > e[2] ? e[0] : e[2] }.max.ceil - x0
          lo = 0 if lo.negative?
          hi = width - 1 if hi >= width
          (lo..hi).each do |i|
            c = cov[i]
            blend_pixel(x0 + i, py, rgb, alpha * (c > 1.0 ? 1.0 : c)) if c > 0.004
          end
        end
      end

      def add_coverage(cov, a, b, weight)
        a = a.clamp(0.0, cov.length.to_f)
        b = b.clamp(0.0, cov.length.to_f)
        return if b <= a

        ia = a.floor
        ib = b.floor
        if ia == ib
          cov[ia] += (b - a) * weight if ia < cov.length
          return
        end
        cov[ia] += (ia + 1 - a) * weight
        (ia + 1...ib).each { |i| cov[i] += weight }
        cov[ib] += (b - ib) * weight if ib < cov.length
      end

      def scale_dasharray(dasharray)
        return dasharray if dasharray.nil? || dasharray == :none || (@scale - 1.0).abs < 1e-6

        dasharray.to_s.split(",").map { |v| (v.to_f * @scale).round(2) }.join(",")
      end

      def raw_draw_line(x1, y1, x2, y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        return unless stroke && stroke != "none" && stroke_width > 0

        rgb = Color.hex_to_rgb(stroke)
        if dasharray && dasharray != :none
          draw_dashed_segment(x1, y1, x2, y2, rgb, stroke_width, dasharray, alpha)
        else
          draw_aa_segment(x1, y1, x2, y2, rgb, stroke_width, alpha)
        end
      end

      def raw_draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        return if points.length < 2 || !stroke || stroke == "none"

        rgb = Color.hex_to_rgb(stroke)
        if dasharray && dasharray != :none
          pattern = dasharray.to_s.split(",").map(&:to_f).select { |v| v > 0 }
          dash_state = pattern.empty? ? nil : { pattern: pattern, idx: 0, rem: pattern[0], draw_on: true }
        end

        points.each_cons(2) do |(x1, y1), (x2, y2)|
          if dash_state
            draw_dashed_segment_stateful(x1, y1, x2, y2, rgb, stroke_width, dash_state, alpha)
          else
            draw_aa_segment(x1, y1, x2, y2, rgb, stroke_width, alpha)
          end
        end
      end

      def raw_draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return if points.length < 3

        fill_polygon_scanline(points, Color.hex_to_rgb(fill), alpha) if fill && fill != "none"
        return unless stroke && stroke != "none" && stroke_width > 0

        raw_draw_polyline(points + [points.first], stroke: stroke, stroke_width: stroke_width, alpha: alpha)
      end

      def raw_draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0)
        w = [width, 0.0].max
        h = [height, 0.0].max
        if fill && fill != "none" && !fill.to_s.start_with?("url(")
          fill_rect_rgba(x, y, w, h, Color.hex_to_rgb(fill), alpha, rx)
        end
        return unless stroke && stroke != "none" && stroke_width > 0

        raw_draw_polyline([[x, y], [x + w, y], [x + w, y + h], [x, y + h], [x, y]],
                          stroke: stroke, stroke_width: stroke_width, alpha: alpha)
      end

      def raw_draw_circle(cx, cy, r, fill: nil, stroke: nil, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        return if r <= 0.0

        fill_circle_rgba(cx, cy, r, Color.hex_to_rgb(fill), alpha) if fill && fill != "none"
        return unless stroke && stroke != "none" && stroke_width > 0

        steps = [(r * 0.9).ceil, 32].max.clamp(32, 180)
        pts = (0..steps).map do |i|
          a = 2.0 * Math::PI * i / steps
          [cx + Math.cos(a) * r, cy + Math.sin(a) * r]
        end
        raw_draw_polyline(pts, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha)
      end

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
        return if points.any? { |px, py| !px.to_f.finite? || !py.to_f.finite? }

        clip = @clip_stack.last
        n = points.length
        # Edges as [ymin, ymax, x at ymin, dx/dy], sorted by ymin. Each scanline keeps only the
        # edges that cross it (an active edge table), so cost grows with crossings, not with
        # rows times all edges.
        edges = []
        ys_min = Float::INFINITY
        ys_max = -Float::INFINITY
        n.times do |i|
          x0, y0 = points[i]
          x1, y1 = points[(i + 1) % n]
          y0 = y0.to_f
          y1 = y1.to_f
          ys_min = y0 if y0 < ys_min
          ys_max = y0 if y0 > ys_max
          next if y0 == y1

          edges << (y0 < y1 ? [y0, y1, x0.to_f, (x1 - x0).to_f / (y1 - y0)] : [y1, y0, x1.to_f, (x0 - x1).to_f / (y0 - y1)])
        end
        return if edges.empty?

        edges.sort_by!(&:first)
        y_start = [ys_min.floor, clip[1]].max
        y_end = [ys_max.ceil, clip[3]].min
        next_edge = 0
        active = []
        (y_start..y_end).each do |py|
          sy = py + 0.5
          # Half-open [ymin, ymax): matches the old "one end above, one at or below" test.
          while next_edge < edges.length && edges[next_edge][0] <= sy
            active << edges[next_edge]
            next_edge += 1
          end
          active.reject! { |e| e[1] <= sy }
          next if active.length < 2

          xs = active.map { |ey0, _ey1, ex0, slope| ex0 + (sy - ey0) * slope }.select { |x| x }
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
        return unless x1.finite? && y1.finite? && x2.finite? && y2.finite?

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

        return unless len2.finite?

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
