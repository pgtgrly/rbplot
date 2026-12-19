# frozen_string_literal: true

require_relative "base"
require_relative "../color"
require_relative "../mathtext"

module Rbplot
  module Backends
    # Pure-Ruby Unicode Braille (2x4 subpixels per character) + ANSI 24-bit Truecolor
    # terminal renderer. Lets any `Rbplot::Figure` render directly inside `rails console`,
    # `irb`, CLI tools, or plain-text CI logs (`color: false`).
    class TerminalBackend < Base
      BRAILLE_BASE = 0x2800
      DOT_BITS = [
        [0x01, 0x08],
        [0x02, 0x10],
        [0x04, 0x20],
        [0x40, 0x80]
      ].freeze

      attr_reader :cols, :rows, :color_enabled

      def initialize(figure, cols: 80, rows: 24, color: true)
        super(figure)
        @cols = cols.to_i
        @rows = rows.to_i
        @color_enabled = color
        @output = ""
      end

      def configure(cols: @cols, rows: @rows, color: @color_enabled)
        @cols = [cols.to_i, 24].max
        @rows = [rows.to_i, 10].max
        @color_enabled = color
        self
      end

      def begin_figure(width:, height:, background:, **_opts)
        @width = width.to_f
        @height = height.to_f
        @bg_hex = background
        @sub_w = @cols * 2
        @sub_h = @rows * 4
        @dots = Array.new(@rows) { Array.new(@cols, 0) }
        @cell_color = Array.new(@rows) { Array.new(@cols, nil) }
        @cell_prio = Array.new(@rows) { Array.new(@cols, -1) }
        @text_cells = Array.new(@rows) { Array.new(@cols, nil) }
        @text_color = Array.new(@rows) { Array.new(@cols, nil) }
        @clip = [0, 0, @sub_w - 1, @sub_h - 1]
        @clip_stack = [@clip]
        @in_series = false
        @grid_cells = {}
      end

      def end_figure
        @grid_cells.each do |(r, c), rgb|
          next if @text_cells[r][c] || !@dots[r][c].zero?

          @text_cells[r][c] = "\u00b7"
          @text_color[r][c] = rgb
        end
        separate_legend_swatches
        lines =(0...@rows).map do |r|
          buf = +""
          last_rgb = nil
          @cols.times do |c|
            if @text_cells[r][c]
              ch = @text_cells[r][c]
              rgb = @text_color[r][c]
            else
              bits = @dots[r][c]
              ch = bits.zero? ? " " : (BRAILLE_BASE + bits).chr(Encoding::UTF_8)
              rgb = bits.zero? ? nil : @cell_color[r][c]
            end

            if @color_enabled && rgb
              if rgb != last_rgb
                buf << "\e[38;2;#{rgb[0]};#{rgb[1]};#{rgb[2]}m"
                last_rgb = rgb
              end
              buf << ch
            else
              if @color_enabled && last_rgb
                buf << "\e[0m"
                last_rgb = nil
              end
              buf << ch
            end
          end
          buf << "\e[0m" if @color_enabled && last_rgb
          buf.rstrip
        end
        @output = lines.join("\n")
      end

      def to_terminal
        @output
      end

      def save(path)
        yield if block_given?
        File.write(path, to_terminal)
        path
      end

      def view
        yield if block_given?
        puts to_terminal
        to_terminal
      end

      def with_clip(x, y, width, height)
        x0, y0 = map_sub(x, y)
        x1, y1 = map_sub(x + width, y + height)
        cur = @clip_stack.last
        @clip_stack.push([
          [cur[0], x0].max,
          [cur[1], y0].max,
          [cur[2], x1].min,
          [cur[3], y1].min
        ])
        yield
      ensure
        @clip_stack.pop
      end

      def with_series(id:, label: nil, color: nil)
        _ = id
        _ = label
        _ = color
        prev = @in_series
        @in_series = true
        yield
      ensure
        @in_series = prev
      end

      def draw_line(x1, y1, x2, y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        _ = stroke_width
        _ = dasharray
        return unless stroke && stroke != "none" && alpha > 0.1

        prio = @in_series ? 2 : (stroke == figure.theme.grid_color || stroke == figure.theme.minor_grid_color ? 0 : 1)
        # Skip dense minor gridlines in terminal mode to keep Braille crisp
        return if prio.zero? && alpha < 0.9

        sx1, sy1 = map_sub(x1, y1)
        sx2, sy2 = map_sub(x2, y2)
        if prio.zero?
          # Gridlines become a faint dotted rule of text dots in otherwise empty cells, drawn
          # last, so they never nick the data or the Braille of a bar.
          grid_rule(sx1, sy1, sx2, sy2, Color.hex_to_rgb(stroke))
          return
        end
        plot_line(sx1, sy1, sx2, sy2, Color.hex_to_rgb(stroke), prio)
      end

      def draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        _ = stroke_width
        _ = dasharray
        return if points.length < 2 || !stroke || stroke == "none" || alpha <= 0.1

        rgb = Color.hex_to_rgb(stroke)
        prio = @in_series ? 2 : 1
        points.each_cons(2) do |(x1, y1), (x2, y2)|
          sx1, sy1 = map_sub(x1, y1)
          sx2, sy2 = map_sub(x2, y2)
          plot_line(sx1, sy1, sx2, sy2, rgb, prio)
        end
      end

      def draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return if points.length < 3

        mapped = points.map { |x, y| map_sub(x, y) }
        if fill && fill != "none" && alpha > 0.12
          rgb = Color.hex_to_rgb(fill)
          fill_sub_polygon(mapped, rgb, @in_series ? 2 : 1, dither: alpha < 0.45)
        end
        if stroke && stroke != "none" && stroke_width > 0
          draw_polyline(points + [points.first], stroke: stroke, stroke_width: stroke_width, alpha: alpha)
        end
      end

      def draw_area_gradient(points, color:, top_alpha: 0.22, bottom_alpha: 0.02)
        _ = top_alpha
        _ = bottom_alpha
        draw_polygon(points, fill: color, stroke: nil, alpha: 0.3)
      end

      def draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        _ = rx
        _ = tooltip
        # Skip full canvas / axes background fills in terminal mode
        return if !@in_series && width >= @width * 0.45 && height >= @height * 0.45 && stroke.nil?

        x0, y0 = map_sub(x, y)
        x1, y1 = map_sub(x + width, y + height)
        if fill && fill != "none" && !fill.to_s.start_with?("url(") && alpha > 0.12
          rgb = Color.hex_to_rgb(fill)
          prio = @in_series ? 2 : 1
          (y0..y1).each do |sy|
            (x0..x1).each { |sx| set_dot(sx, sy, rgb, prio) }
          end
        end
        if stroke && stroke != "none" && stroke_width > 0
          rgb = Color.hex_to_rgb(stroke)
          prio = @in_series ? 2 : 1
          plot_line(x0, y0, x1, y0, rgb, prio)
          plot_line(x1, y0, x1, y1, rgb, prio)
          plot_line(x1, y1, x0, y1, rgb, prio)
          plot_line(x0, y1, x0, y0, rgb, prio)
        end
      end

      def draw_gradient_rect(x, y, width, height, stops:, stroke: nil, stroke_width: 0.7)
        bands = [stops.length, 6].max
        bh = height.to_f / bands
        bands.times do |i|
          idx = (i.to_f / (bands - 1) * (stops.length - 1)).round
          draw_rect(x, y + i * bh, width, bh, fill: stops[idx][1])
        end
        draw_rect(x, y, width, height, fill: nil, stroke: stroke, stroke_width: stroke_width) if stroke
      end

      def draw_circle(cx, cy, r, fill: nil, stroke: nil, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        _ = dasharray
        steps = 48
        pts = (0..steps).map do |i|
          a = 2.0 * Math::PI * i / steps
          [cx + Math.cos(a) * r, cy + Math.sin(a) * r]
        end
        draw_polygon(pts[0...-1], fill: fill, stroke: nil, alpha: alpha) if fill && fill != "none" && @in_series
        draw_polyline(pts, stroke: stroke, stroke_width: stroke_width, alpha: alpha) if stroke && stroke_width > 0
      end

      def draw_marker(x, y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        _ = shape
        _ = size
        _ = edgecolor
        _ = edgewidth
        _ = alpha
        _ = tooltip
        sx, sy = map_sub(x, y)
        rgb = Color.hex_to_rgb(color)
        set_dot(sx, sy, rgb, 3)
        set_dot(sx + 1, sy, rgb, 3)
        set_dot(sx, sy + 1, rgb, 3)
      end

      def draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill:, stroke: nil, stroke_width: 1.0, alpha: 1.0, tooltip: nil)
        _ = tooltip
        steps = [((start_deg - end_deg).abs / 6.0).ceil, 6].max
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
        draw_line(x1, y1, x2, y2, stroke: color, stroke_width: stroke_width, alpha: alpha)
        sx, sy = map_sub(x2, y2)
        set_dot(sx, sy, Color.hex_to_rgb(color), 3)
      end

      def draw_text(x, y, text, color:, size: 12.0, weight: 400, anchor: :start, baseline: :auto,
                    rotate: 0.0, family: nil, alpha: 1.0, tabular_nums: false, letter_spacing: nil)
        _ = size
        _ = weight
        _ = baseline
        _ = family
        _ = alpha
        _ = tabular_nums
        _ = letter_spacing
        return if rotate.to_f.abs > 15.0 # skip vertical rotated y-labels in terminal grid

        str = MathText.to_unicode(text).strip
        return if str.empty?

        col = ((x.to_f / @width) * (@cols - 1)).round
        # The same mapping as the Braille dots (sub-pixel row / 4), so a label sits on the
        # same row as the gridline, tick or legend swatch it belongs to.
        row = (map_sub(x, y)[1] / 4).clamp(0, @rows - 1)
        start_c = case anchor.to_sym
                  when :middle then col - str.length / 2
                  when :end then col - str.length + 1
                  else col
                  end
        rgb = Color.hex_to_rgb(color)

        # If target row already has text at overlapping columns (e.g. compact terminal heights), nudge down 1 row
        overlap = (0...str.length).any? do |i|
          tc = start_c + i
          tc >= 0 && tc < @cols && !@text_cells[row][tc].nil?
        end
        if overlap && row + 1 < @rows
          next_clear = (0...str.length).none? do |i|
            tc = start_c + i
            tc >= 0 && tc < @cols && (!@text_cells[row + 1][tc].nil? || @cell_prio[row + 1][tc] >= 2)
          end
          row += 1 if next_clear
        end

        # A label that would land on data (a value label on a bar top) moves up a row.
        on_data = ->(r) { (0...str.length).any? { |i| (tc = start_c + i).between?(0, @cols - 1) && @cell_prio[r][tc] >= 2 } }
        row -= 1 if on_data.call(row) && row.positive? && !on_data.call(row - 1)

        str.each_char.with_index do |ch, i|
          tc = start_c + i
          next if tc < 0 || tc >= @cols
          next if @cell_prio[row][tc] >= 2
          next unless @text_cells[row][tc].nil?

          @text_cells[row][tc] = ch
          @text_color[row][tc] = rgb
        end
      end

      private

      # Terminal glyphs are wider than the font the layout measured, so a legend reads
      # "sin⠠⠤cos". Where a label is followed by a short stroke and then another label,
      # blank the first cell of the stroke so each swatch sits with its own label.
      def separate_legend_swatches
        label = ->(r, c) { (t = @text_cells[r][c]) && t != "\u00b7" && t != " " }
        @rows.times do |r|
          (1...@cols).each do |c|
            next unless label.call(r, c - 1) && @text_cells[r][c].nil? && !@dots[r][c].zero?
            next unless ((c + 1)..(c + 3)).any? { |k| k < @cols && label.call(r, k) }

            @dots[r][c] = 0
          end
        end
      end

      # Records a horizontal or vertical gridline as cells for end_figure: every other column
      # on a row, every row on a column.
      def grid_rule(sx1, sy1, sx2, sy2, rgb)
        clip = @clip_stack.last
        if (sy1 - sy2).abs <= (sx1 - sx2).abs
          r = (sy1 / 4).clamp(0, @rows - 1)
          c0, c1 = [sx1, sx2].minmax.map { |v| (v.clamp(clip[0], clip[2]) / 2) }
          (c0..c1).each { |c| @grid_cells[[r, c]] = rgb if c.even? && c.between?(0, @cols - 1) }
        else
          c = (sx1 / 2).clamp(0, @cols - 1)
          r0, r1 = [sy1, sy2].minmax.map { |v| (v.clamp(clip[1], clip[3]) / 4) }
          (r0..r1).each { |r| @grid_cells[[r, c]] = rgb if r.between?(0, @rows - 1) }
        end
      end

      def map_sub(x, y)
        [
          safe_round((x.to_f / @width) * (@sub_w - 1)),
          safe_round((y.to_f / @height) * (@sub_h - 1))
        ]
      end

      # Off-canvas but finite, so overflowed geometry is clipped instead of raising.
      def safe_round(v)
        return (v.positive? ? 1_000_000 : -1_000_000) unless v.finite?

        v.clamp(-1_000_000.0, 1_000_000.0).round
      end

      def set_dot(sx, sy, rgb, prio)
        clip = @clip_stack.last
        return if sx < clip[0] || sx > clip[2] || sy < clip[1] || sy > clip[3]
        return if sx < 0 || sx >= @sub_w || sy < 0 || sy >= @sub_h

        c = sx / 2
        r = sy / 4
        @dots[r][c] |= DOT_BITS[sy % 4][sx % 2]
        if prio >= @cell_prio[r][c]
          @cell_prio[r][c] = prio
          @cell_color[r][c] = rgb
        end
      end

      def plot_line(x0, y0, x1, y1, rgb, prio, step: 1)
        dx = (x1 - x0).abs
        dy = (y1 - y0).abs
        sx = x0 < x1 ? 1 : -1
        sy = y0 < y1 ? 1 : -1
        err = dx - dy
        count = 0

        loop do
          set_dot(x0, y0, rgb, prio) if (count % step).zero?
          break if x0 == x1 && y0 == y1

          e2 = 2 * err
          if e2 > -dy
            err -= dy
            x0 += sx
          end
          if e2 < dx
            err += dx
            y0 += sy
          end
          count += 1
          break if count > 2000
        end
      end

      def fill_sub_polygon(pts, rgb, prio, dither: false)
        ys = pts.map(&:last)
        y_min = [ys.min, 0].max
        y_max = [ys.max, @sub_h - 1].min
        n = pts.length

        (y_min..y_max).each do |sy|
          xs = []
          n.times do |i|
            x0, y0 = pts[i]
            x1, y1 = pts[(i + 1) % n]
            next if (y0 > sy && y1 > sy) || (y0 <= sy && y1 <= sy)

            t = (sy - y0) / (y1 - y0).to_f
            xs << (x0 + t * (x1 - x0)).round
          end
          xs.sort!
          i = 0
          while i + 1 < xs.length
            (xs[i]..xs[i + 1]).each do |sx|
              next if dither && ((sx + sy) % 2 != 0)

              set_dot(sx, sy, rgb, prio)
            end
            i += 2
          end
        end
      end
    end

    register(:terminal, TerminalBackend)
  end
end
