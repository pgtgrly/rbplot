# frozen_string_literal: true

require_relative "base"
require_relative "../color"
require_relative "../data"
require_relative "../scale"
require_relative "../ticker"

module Rbplot
  module Artist
    # Shared pure-Ruby statistical and computational geometry helpers
    # (Gaussian KDE, OLS linear/polynomial regression with 95% CI, 4-triangle contour clipping).
    module MathHelpers
      module_function

      # Pure-Ruby Gaussian Kernel Density Estimator using Silverman's rule of thumb.
      def gaussian_kde(values, gridsize: 80, bw: :silverman, cut: 2.0, range: nil)
        arr = Data.to_array(values).compact.map(&:to_f).select(&:finite?)
        raise InvalidDataError, "KDE requires at least 2 finite values" if arr.length < 2

        n = arr.length.to_f
        mean = arr.sum / n
        var = arr.sum { |v| (v - mean)**2 } / [n - 1.0, 1.0].max
        std = Math.sqrt([var, 0.0].max)
        sorted = arr.sort
        iqr = Data.percentile(sorted, 75) - Data.percentile(sorted, 25)
        sigma = if iqr > 0 && std > 0
                  [std, iqr / 1.34].min
                elsif std > 0
                  std
                else
                  1.0
                end

        h = case bw
            when Numeric then [bw.to_f, 1e-6].max
            when :scott then [sigma * (n**(-0.2)), 1e-6].max
            else [0.9 * sigma * (n**(-0.2)), 1e-6].max # Silverman robust rule
            end

        lo, hi = if range
                   [range[0].to_f, range[1].to_f]
                 else
                   [sorted.first - cut * h, sorted.last + cut * h]
                 end
        if (hi - lo).abs < 1e-12
          lo -= 1.0
          hi += 1.0
        end

        steps = [gridsize.to_i, 16].max
        dx = (hi - lo) / (steps - 1).to_f
        inv_norm = 1.0 / (n * h * Math.sqrt(2.0 * Math::PI))

        xs = Array.new(steps) { |i| lo + i * dx }
        if Native.enabled?
          return { x: xs, y: Native.kde_sums(arr, xs, h).map { |sum| sum * inv_norm }, bandwidth: h }
        end

        ys = xs.map do |xg|
          sum = 0.0
          arr.each do |v|
            u = (xg - v) / h
            sum += Math.exp(-0.5 * u * u) if u.abs < 6.0
          end
          sum * inv_norm
        end

        { x: xs, y: ys, bandwidth: h }
      end

      # Solves dense linear system A*x = b via Gaussian elimination with partial pivoting.
      def solve_linear_system(a_mat, b_vec)
        n = b_vec.length
        m = a_mat.each_with_index.map { |row, i| row.map(&:to_f) + [b_vec[i].to_f] }

        n.times do |col|
          pivot = (col...n).max_by { |r| m[r][col].abs }
          return nil if m[pivot][col].abs < 1e-12

          m[col], m[pivot] = m[pivot], m[col] if pivot != col
          piv_val = m[col][col]
          (col..n).each { |j| m[col][j] /= piv_val }

          n.times do |r|
            next if r == col

            factor = m[r][col]
            next if factor.abs < 1e-15

            (col..n).each { |j| m[r][j] -= factor * m[col][j] }
          end
        end

        m.map { |row| row[n] }
      end

      # Matrix inversion via Gauss-Jordan elimination (small p x p design covariance matrices).
      def invert_matrix(mat)
        n = mat.length
        aug = mat.each_with_index.map do |row, i|
          row.map(&:to_f) + Array.new(n) { |j| i == j ? 1.0 : 0.0 }
        end

        n.times do |col|
          pivot = (col...n).max_by { |r| aug[r][col].abs }
          return nil if aug[pivot][col].abs < 1e-12

          aug[col], aug[pivot] = aug[pivot], aug[col] if pivot != col
          piv_val = aug[col][col]
          (0...(2 * n)).each { |j| aug[col][j] /= piv_val }

          n.times do |r|
            next if r == col

            factor = aug[r][col]
            next if factor.abs < 1e-15

            (0...(2 * n)).each { |j| aug[r][j] -= factor * aug[col][j] }
          end
        end

        aug.map { |row| row[n, n] }
      end

      # Clips a polygon of [x, y, z] vertices to the half-space z >= threshold (or z <= threshold).
      def clip_poly_z(poly, threshold, keep_above:)
        return [] if poly.empty?

        out = []
        n = poly.length
        n.times do |i|
          curr = poly[i]
          prev = poly[(i - 1) % n]
          curr_in = keep_above ? (curr[2] >= threshold) : (curr[2] <= threshold)
          prev_in = keep_above ? (prev[2] >= threshold) : (prev[2] <= threshold)

          if curr_in != prev_in
            dz = curr[2] - prev[2]
            t = dz.abs < 1e-15 ? 0.5 : (threshold - prev[2]) / dz
            t = t.clamp(0.0, 1.0)
            out << [
              prev[0] + t * (curr[0] - prev[0]),
              prev[1] + t * (curr[1] - prev[1]),
              threshold
            ]
          end
          out << curr if curr_in
        end
        out
      end

      # Decomposes a grid cell into 4 center-pivoted triangles (eliminates Marching Squares saddle ambiguity).
      def cell_triangles(x0, x1, y0, y1, z00, z10, z11, z01)
        xm = (x0 + x1) * 0.5
        ym = (y0 + y1) * 0.5
        zm = (z00 + z10 + z11 + z01) * 0.25
        c = [xm, ym, zm]
        p00 = [x0, y0, z00]
        p10 = [x1, y0, z10]
        p11 = [x1, y1, z11]
        p01 = [x0, y1, z01]
        [
          [p00, p10, c],
          [p10, p11, c],
          [p11, p01, c],
          [p01, p00, c]
        ]
      end

      # Normalizes 1D or 2D meshgrid coordinate inputs for contour / quiver.
      def normalize_grid(x, y, z)
        z_mat = Data.to_matrix(z)
        raise InvalidDataError, "Grid Z must be a non-empty 2D array" if z_mat.empty? || z_mat.first.empty?

        x = Data.to_array(x) unless x.nil?
        y = Data.to_array(y) unless y.nil?

        ny = z_mat.length
        nx = z_mat.first.length
        xs = if x.nil?
               (0...nx).map(&:to_f)
             elsif x.first.is_a?(Array)
               x.first.map(&:to_f)
             else
               Data.to_array(x).map(&:to_f)
             end
        ys = if y.nil?
               (0...ny).map(&:to_f)
             elsif y.first.is_a?(Array)
               y.map { |row| row.first.to_f }
             else
               Data.to_array(y).map(&:to_f)
             end
        raise InvalidDataError, "Grid dimensions mismatch: x(#{xs.length}) vs z cols(#{nx})" unless xs.length == nx
        raise InvalidDataError, "Grid dimensions mismatch: y(#{ys.length}) vs z rows(#{ny})" unless ys.length == ny

        [xs, ys, z_mat]
      end
    end

    # Filled 2D Contour plot (Marching Squares via 4-triangle saddle-free iso-band clipping).
    class ContourfSeries < Base
      attr_reader :xs, :ys, :z, :levels, :cmap, :vmin, :vmax

      def initialize(x, y, z, levels: 10, cmap: :viridis, vmin: nil, vmax: nil, alpha: 0.94, zorder: 1)
        super(zorder: zorder, alpha: alpha)
        @xs, @ys, @z = MathHelpers.normalize_grid(x, y, z)
        @cmap = cmap.to_sym

        finite_z = @z.flatten.select(&:finite?)
        zmin = vmin ? vmin.to_f : (finite_z.min || 0.0)
        zmax = vmax ? vmax.to_f : (finite_z.max || 1.0)
        zmax = zmin + 1.0 if (zmax - zmin).abs < 1e-12

        @levels = if levels.is_a?(Array)
                    levels.map(&:to_f).sort
                  else
                    n = [levels.to_i, 2].max
                    (0..n).map { |i| zmin + (zmax - zmin) * i / n.to_f }
                  end
        @vmin = @levels.first
        @vmax = @levels.last
      end

      def colormapped?
        true
      end

      def auto_colorbar?
        true
      end

      def data_bounds
        { xmin: @xs.min, xmax: @xs.max, ymin: @ys.min, ymax: @ys.max }
      end

      def draw(renderer, transform)
        return unless @visible

        ny = @ys.length
        nx = @xs.length
        nbands = @levels.length - 1
        return if nbands < 1

        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)

        (0...(ny - 1)).each do |r|
          y0 = @ys[r]
          y1 = @ys[r + 1]
          (0...(nx - 1)).each do |c|
            z00 = @z[r][c]
            z10 = @z[r][c + 1]
            z11 = @z[r + 1][c + 1]
            z01 = @z[r + 1][c]
            next unless z00.finite? && z10.finite? && z11.finite? && z01.finite?

            cell_min = [z00, z10, z11, z01].min
            cell_max = [z00, z10, z11, z01].max
            x0 = @xs[c]
            x1 = @xs[c + 1]
            tris = nil

            nbands.times do |b|
              lo = @levels[b]
              hi = @levels[b + 1]
              next if cell_max < lo || cell_min > hi

              mid_z = (lo + hi) * 0.5
              col = Color.colormap(@cmap, (mid_z - @vmin) / span)

              # Fast path: entire cell sits strictly inside one band -> 1 quad instead of 4 triangles
              if cell_min >= lo && cell_max <= hi
                p00 = transform.data_to_px(x0, y0)
                p10 = transform.data_to_px(x1, y0)
                p11 = transform.data_to_px(x1, y1)
                p01 = transform.data_to_px(x0, y1)
                renderer.draw_polygon([p00, p10, p11, p01], fill: col, stroke: col, stroke_width: 0.4, alpha: @alpha)
                next
              end

              tris ||= MathHelpers.cell_triangles(x0, x1, y0, y1, z00, z10, z11, z01)
              tris.each do |tri|
                poly = MathHelpers.clip_poly_z(tri, lo, keep_above: true)
                next if poly.length < 3

                poly = MathHelpers.clip_poly_z(poly, hi, keep_above: false)
                next if poly.length < 3

                pts = poly.map { |px, py, _| transform.data_to_px(px, py) }
                renderer.draw_polygon(pts, fill: col, stroke: col, stroke_width: 0.35, alpha: @alpha)
              end
            end
          end
        end
      end
    end

    # 2D Iso-Contour line plot with optional inline numeric level labels (`clabel: true`).
    class ContourSeries < Base
      attr_reader :xs, :ys, :z, :levels, :cmap, :vmin, :vmax

      def initialize(x, y, z, levels: 8, colors: nil, cmap: :viridis, linewidths: 1.15,
                     clabel: false, fmt: "%.1f", vmin: nil, vmax: nil, alpha: 0.92, zorder: 2)
        super(zorder: zorder, alpha: alpha)
        @xs, @ys, @z = MathHelpers.normalize_grid(x, y, z)
        @colors = colors ? (colors.is_a?(Array) ? colors.map { |c| Color.resolve(c) } : [Color.resolve(colors)]) : nil
        @cmap = cmap.to_sym
        @linewidth = linewidths.to_f
        @clabel = clabel
        @fmt = fmt

        finite_z = @z.flatten.select(&:finite?)
        zmin = vmin ? vmin.to_f : (finite_z.min || 0.0)
        zmax = vmax ? vmax.to_f : (finite_z.max || 1.0)
        zmax = zmin + 1.0 if (zmax - zmin).abs < 1e-12

        @levels = if levels.is_a?(Array)
                    levels.map(&:to_f).sort
                  else
                    n = [levels.to_i, 2].max
                    (1...n).map { |i| zmin + (zmax - zmin) * i / n.to_f }
                  end
        @vmin = zmin
        @vmax = zmax
      end

      def colormapped?
        @colors.nil?
      end

      def data_bounds
        { xmin: @xs.min, xmax: @xs.max, ymin: @ys.min, ymax: @ys.max }
      end

      def draw(renderer, transform)
        return unless @visible

        ny = @ys.length
        nx = @xs.length
        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)

        @levels.each_with_index do |lv, li|
          col = if @colors
                  @colors[li % @colors.length]
                else
                  Color.colormap(@cmap, (lv - @vmin) / span)
                end
          dash = lv < 0 ? "5,3" : nil

          segments = []
          (0...(ny - 1)).each do |r|
            y0 = @ys[r]
            y1 = @ys[r + 1]
            (0...(nx - 1)).each do |c|
              z00 = @z[r][c]
              z10 = @z[r][c + 1]
              z11 = @z[r + 1][c + 1]
              z01 = @z[r + 1][c]
              next unless z00.finite? && z10.finite? && z11.finite? && z01.finite?
              next if lv < [z00, z10, z11, z01].min || lv > [z00, z10, z11, z01].max

              MathHelpers.cell_triangles(@xs[c], @xs[c + 1], y0, y1, z00, z10, z11, z01).each do |tri|
                pts = triangle_contour_segment(tri, lv)
                segments << pts if pts
              end
            end
          end

          next if segments.empty?

          segments.each do |(a, b)|
            p0 = transform.data_to_px(a[0], a[1])
            p1 = transform.data_to_px(b[0], b[1])
            renderer.draw_line(p0[0], p0[1], p1[0], p1[1],
                               stroke: col, stroke_width: @linewidth, dasharray: dash, alpha: @alpha)
          end

          if @clabel
            mid_seg = segments[segments.length / 2]
            mx = (mid_seg[0][0] + mid_seg[1][0]) * 0.5
            my = (mid_seg[0][1] + mid_seg[1][1]) * 0.5
            px, py = transform.data_to_px(mx, my)
            lbl = format(@fmt, lv)
            lbl_col = @colors ? col : transform.theme.text_color
            renderer.draw_text(px, py, lbl, color: lbl_col, size: 8.8, weight: 600,
                               anchor: :middle, baseline: :central, tabular_nums: true)
          end
        end
      end

      private

      def triangle_contour_segment(tri, level)
        crossings = []
        3.times do |i|
          a = tri[i]
          b = tri[(i + 1) % 3]
          da = a[2] - level
          db = b[2] - level
          next if (da > 0 && db > 0) || (da < 0 && db < 0)
          next if da.zero? && db.zero?

          t = (a[2] - b[2]).abs < 1e-15 ? 0.5 : (level - a[2]) / (b[2] - a[2])
          next if t < 0.0 || t > 1.0

          pt = [a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])]
          unless crossings.any? { |c| (c[0] - pt[0]).abs < 1e-9 && (c[1] - pt[1]).abs < 1e-9 }
            crossings << pt
          end
        end
        crossings.length == 2 ? crossings : nil
      end
    end

    # Violin Plot: pure-Ruby mirrored Gaussian KDE distributions with inner IQR box & median dot.
    class ViolinPlotSeries < Base
      attr_reader :positions, :kdes, :stats, :color, :width

      def initialize(datasets, positions: nil, color:, edgecolor: nil, median_color: "#ffffff",
                     width: 0.68, bw: :silverman, showmedians: true, showextrema: true,
                     showbox: true, alpha: 0.55, zorder: 3)
        super(zorder: zorder, alpha: alpha)
        list = datasets.first.is_a?(Array) ? datasets : [datasets]
        @stats = list.map { |ds| Data.boxplot_stats(ds) }
        @kdes = list.map { |ds| MathHelpers.gaussian_kde(ds, gridsize: 64, bw: bw, cut: 1.5) }
        @positions = positions ? positions.map(&:to_f) : (1..list.length).map(&:to_f)
        @color = color.is_a?(Array) ? color.map { |c| Color.resolve(c) } : Color.resolve(color)
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
        @median_color = Color.resolve(median_color)
        @width = width.to_f
        @showmedians = showmedians
        @showextrema = showextrema
        @showbox = showbox
      end

      def data_bounds
        return nil if @kdes.empty?

        half = @width / 2.0
        ymin = @kdes.map { |k| k[:x].min }.min
        ymax = @kdes.map { |k| k[:x].max }.max
        { xmin: @positions.min - half - 0.25, xmax: @positions.max + half + 0.25, ymin: ymin, ymax: ymax }
      end

      def draw(renderer, transform)
        return unless @visible

        half = @width / 2.0
        ink = @edgecolor || transform.theme.text_color

        @kdes.each_with_index do |kde, i|
          pos = @positions[i]
          st = @stats[i]
          fill = @color.is_a?(Array) ? @color[i % @color.length] : @color
          max_d = kde[:y].max.to_f
          max_d = 1.0 if max_d <= 1e-15

          right_pts = []
          left_pts = []
          kde[:x].each_with_index do |yv, j|
            dx = (kde[:y][j] / max_d) * half
            right_pts << transform.data_to_px(pos + dx, yv)
            left_pts << transform.data_to_px(pos - dx, yv)
          end
          poly = right_pts + left_pts.reverse
          renderer.draw_polygon(poly, fill: fill, stroke: fill, stroke_width: 1.3, alpha: @alpha)

          if @showextrema
            wx, wy_lo = transform.data_to_px(pos, st[:whisker_low])
            _, wy_hi = transform.data_to_px(pos, st[:whisker_high])
            renderer.draw_line(wx, wy_lo, wx, wy_hi, stroke: ink, stroke_width: 1.2, alpha: 0.8)
          end

          if @showbox
            bx0, by0 = transform.data_to_px(pos - half * 0.14, st[:q1])
            bx1, by1 = transform.data_to_px(pos + half * 0.14, st[:q3])
            tip = "Q1: #{Ticker.trim_float(st[:q1], 2)}, Median: #{Ticker.trim_float(st[:median], 2)}, Q3: #{Ticker.trim_float(st[:q3], 2)}"
            renderer.draw_rect(
              [bx0, bx1].min, [by0, by1].min, [(bx1 - bx0).abs, 4.0].max, (by1 - by0).abs,
              fill: ink, stroke: nil, alpha: 0.85, rx: 2.0, tooltip: tip
            )
          end

          if @showmedians
            mx, my = transform.data_to_px(pos, st[:median])
            dot_col = Color.contrast_ratio(@median_color, ink) >= 3.0 ? @median_color : Color.accessible_text_on(ink)
            renderer.draw_marker(mx, my, shape: :solid_circle, size: 3.2, color: dot_col,
                                 tooltip: "Median: #{Ticker.trim_float(st[:median], 2)}")
          end
        end
      end
    end

    # 1D Smooth Kernel Density Estimate curve (with optional gradient fill & marginal rug ticks).
    class KdeSeries < Base
      attr_reader :x, :y, :values, :color, :bandwidth

      def initialize(values, color:, bw: :silverman, gridsize: 90, fill: true, rug: false,
                     linewidth: 2.2, alpha: 0.22, label: nil, zorder: 3)
        super(zorder: zorder, alpha: alpha, label: label)
        @values = Data.to_array(values).compact.map(&:to_f).select(&:finite?)
        res = MathHelpers.gaussian_kde(@values, gridsize: gridsize, bw: bw)
        @x = res[:x]
        @y = res[:y]
        @bandwidth = res[:bandwidth]
        @color = Color.resolve(color)
        @fill = fill
        @rug = rug
        @linewidth = linewidth.to_f
      end

      def zero_anchored?
        true
      end

      def data_bounds
        { xmin: @x.min, xmax: @x.max, ymin: 0.0, ymax: @y.max * 1.05 }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :line, color: @color, linewidth: @linewidth, linestyle: nil }]
      end

      def direct_label_anchor(transform)
        return nil if @label.nil? || @label.to_s.empty? || !@visible

        peak_i = @y.each_with_index.max_by { |v, _| v }[1]
        px, py = transform.data_to_px(@x[peak_i], @y[peak_i])
        { x: px, y: py, label: @label.to_s, color: @color }
      end

      def draw(renderer, transform)
        return unless @visible

        pts = @x.each_with_index.map { |xv, i| transform.data_to_px(xv, @y[i]) }
        if @fill
          base_left = transform.data_to_px(@x.first, 0.0)
          base_right = transform.data_to_px(@x.last, 0.0)
          poly = pts + [base_right, base_left]
          if transform.theme.area_gradient && renderer.respond_to?(:draw_area_gradient)
            renderer.draw_area_gradient(poly, color: @color, top_alpha: [@alpha, 0.26].min, bottom_alpha: 0.02)
          else
            renderer.draw_polygon(poly, fill: @color, stroke: nil, alpha: @alpha)
          end
        end

        renderer.draw_polyline(pts, stroke: @color, stroke_width: @linewidth, alpha: 1.0)

        if @rug
          box = transform.plot_box
          y_bot = box[:y] + box[:height]
          tick_h = [box[:height] * 0.045, 7.0].max
          @values.each do |v|
            px, _ = transform.data_to_px(v, 0.0)
            renderer.draw_line(px, y_bot, px, y_bot - tick_h, stroke: @color, stroke_width: 1.0, alpha: 0.55)
          end
        end
      end
    end

    # Marginal Rug plot along the bottom of the axes.
    class RugSeries < Base
      attr_reader :values, :color

      def initialize(values, color:, height: 0.045, linewidth: 1.1, alpha: 0.65, label: nil, zorder: 4)
        super(zorder: zorder, alpha: alpha, label: label)
        @values = Data.to_array(values).compact.map(&:to_f).select(&:finite?)
        @color = Color.resolve(color)
        @height = height.to_f
        @linewidth = linewidth.to_f
      end

      def data_bounds
        return nil if @values.empty?

        { xmin: @values.min, xmax: @values.max, ymin: 0.0, ymax: 1.0 }
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        y_bot = box[:y] + box[:height]
        tick_h = [box[:height] * @height, 6.0].max
        @values.each do |v|
          next unless transform.xscale.valid_value?(v)

          px, _ = transform.data_to_px(v, transform.ylim[0])
          renderer.draw_line(px, y_bot, px, y_bot - tick_h, stroke: @color, stroke_width: @linewidth, alpha: @alpha)
        end
      end
    end

    # 2D Hexagonal Binning plot (equilateral pixel hexagons with colormap & automatic colorbar).
    class HexbinSeries < Base
      attr_reader :x, :y, :gridsize, :cmap, :vmin, :vmax, :bins

      # regular: true lays the hexagons out in data units (rows dx * sqrt(3) apart), so they are
      # regular on equal-aspect axes such as maps; the default fits gridsize hexagons across
      # the plot whatever the aspect.
      def initialize(x, y, c: nil, gridsize: 16, cmap: :viridis, mincnt: 1,
                     edgecolor: nil, edgewidth: 0.5, alpha: 0.95, zorder: 2, regular: false)
        super(zorder: zorder, alpha: alpha)
        @regular = regular
        @x = Data.to_array(x).map(&:to_f)
        @y = Data.to_array(y).map(&:to_f)
        raise InvalidDataError, "hexbin requires equal-length x and y arrays" unless @x.length == @y.length

        @c = c ? Data.to_array(c).map(&:to_f) : nil
        @gridsize = [gridsize.to_i, 4].max
        @cmap = cmap.to_sym
        @mincnt = [mincnt.to_i, 1].max
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
        @edgewidth = edgewidth.to_f

        compute_bins!
      end

      def colormapped?
        true
      end

      def auto_colorbar?
        true
      end

      def data_bounds
        xs = @x.select(&:finite?)
        ys = @y.select(&:finite?)
        return nil if xs.empty? || ys.empty?

        { xmin: xs.min, xmax: xs.max, ymin: ys.min, ymax: ys.max }
      end

      def draw(renderer, transform)
        return unless @visible || @bins.empty?

        box = transform.plot_box
        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)
        # Pixel hex radius so hexagons are perfectly regular on screen
        r_px = box[:width] / (@gridsize * Math.sqrt(3.0))
        if @regular
          x0, = transform.data_to_px(0.0, 0.0)
          x1, = transform.data_to_px(@dx, 0.0)
          r_px = (x1 - x0).abs / Math.sqrt(3.0)
        end
        stroke_col = @edgecolor || transform.theme.axes_facecolor

        @bins.each_value do |bin|
          next if bin[:count] < @mincnt

          val = @c ? (bin[:sum] / bin[:count].to_f) : bin[:count].to_f
          col = Color.colormap(@cmap, (val - @vmin) / span)
          cx, cy = transform.data_to_px(bin[:cx], bin[:cy])

          pts = (0...6).map do |k|
            ang = (60.0 * k - 30.0) * Math::PI / 180.0
            [cx + Math.cos(ang) * r_px * 1.02, cy + Math.sin(ang) * r_px * 1.02]
          end
          renderer.draw_polygon(pts, fill: col, stroke: stroke_col, stroke_width: @edgewidth, alpha: @alpha)
        end
      end

      private

      def compute_bins!
        xs = @x.select(&:finite?)
        ys = @y.select(&:finite?)
        @bins = {}
        @vmin = 0.0
        @vmax = 1.0
        return if xs.empty? || ys.empty?

        xmin, xmax = xs.minmax
        ymin, ymax = ys.minmax
        xspan = (xmax - xmin).abs < 1e-12 ? 1.0 : (xmax - xmin)
        yspan = (ymax - ymin).abs < 1e-12 ? 1.0 : (ymax - ymin)

        dx = xspan / @gridsize.to_f
        dy = @regular ? dx * Math.sqrt(3.0) : yspan / (@gridsize * 0.72).to_f
        @dx = dx

        @x.each_with_index do |xv, i|
          yv = @y[i]
          next unless xv.finite? && yv.finite?

          # Dual offset-grid nearest hex center assignment
          c1 = ((xv - xmin) / dx).round
          r1 = ((yv - ymin) / dy).round
          cx1 = xmin + c1 * dx
          cy1 = ymin + r1 * dy

          c2 = ((xv - xmin - dx * 0.5) / dx).round
          r2 = ((yv - ymin - dy * 0.5) / dy).round
          cx2 = xmin + (c2 + 0.5) * dx
          cy2 = ymin + (r2 + 0.5) * dy

          d1 = ((xv - cx1) / dx)**2 + ((yv - cy1) / dy)**2
          d2 = ((xv - cx2) / dx)**2 + ((yv - cy2) / dy)**2
          key, hcx, hcy = d1 <= d2 ? [[0, c1, r1], cx1, cy1] : [[1, c2, r2], cx2, cy2]

          b = (@bins[key] ||= { cx: hcx, cy: hcy, count: 0, sum: 0.0 })
          b[:count] += 1
          b[:sum] += @c[i] if @c && @c[i]&.finite?
        end

        vals = @bins.values.select { |b| b[:count] >= @mincnt }.map { |b| @c ? b[:sum] / b[:count] : b[:count].to_f }
        unless vals.empty?
          @vmin = @c ? vals.min : 0.0
          @vmax = vals.max
          @vmax = @vmin + 1.0 if (@vmax - @vmin).abs < 1e-12
        end
      end
    end

    # 2D Vector Field (Quiver) plot with optional magnitude colormapping.
    class QuiverSeries < Base
      attr_reader :x, :y, :u, :v, :cmap, :vmin, :vmax

      def initialize(x, y, u, v, color: nil, cmap: nil, scale: nil,
                     linewidth: 1.4, alpha: 0.92, label: nil, zorder: 3)
        super(zorder: zorder, alpha: alpha, label: label)
        x, y, u, v = [x, y, u, v].map { |a| Data.plain(a) }
        if u.first.is_a?(Array)
          xs, ys, u_mat = MathHelpers.normalize_grid(x, y, u)
          _, _, v_mat = MathHelpers.normalize_grid(x, y, v)
          @x = []
          @y = []
          @u = []
          @v = []
          ys.each_with_index do |yv, r|
            xs.each_with_index do |xv, c|
              @x << xv
              @y << yv
              @u << u_mat[r][c]
              @v << v_mat[r][c]
            end
          end
        else
          @x = Data.to_array(x).map(&:to_f)
          @y = Data.to_array(y).map(&:to_f)
          @u = Data.to_array(u).map(&:to_f)
          @v = Data.to_array(v).map(&:to_f)
        end
        unless [@y, @u, @v].all? { |a| a.length == @x.length }
          raise InvalidDataError, "quiver needs x, y, u and v of the same length (got #{[@x, @y, @u, @v].map(&:length).join(', ')})"
        end

        @mags = @u.each_with_index.map { |uv, i| Math.hypot(uv, @v[i]) }
        @vmin = @mags.min || 0.0
        @vmax = @mags.max || 1.0
        @vmax = @vmin + 1.0 if (@vmax - @vmin).abs < 1e-12
        @color = color ? Color.resolve(color) : nil
        @cmap = cmap ? cmap.to_sym : nil
        @scale = scale&.to_f
        @linewidth = linewidth.to_f
      end

      def colormapped?
        !@cmap.nil?
      end

      def data_bounds
        xs = @x.select(&:finite?)
        ys = @y.select(&:finite?)
        return nil if xs.empty? || ys.empty?

        dx = (xs.max - xs.min).abs
        dy = (ys.max - ys.min).abs
        pad_x = dx > 0 ? dx * 0.08 : 0.5
        pad_y = dy > 0 ? dy * 0.08 : 0.5
        { xmin: xs.min - pad_x, xmax: xs.max + pad_x, ymin: ys.min - pad_y, ymax: ys.max + pad_y }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        col = @color || (@cmap ? Color.colormap(@cmap, 0.7) : "#0f766e")
        [{ label: @label.to_s, kind: :line, color: col, linewidth: @linewidth, linestyle: nil }]
      end

      def draw(renderer, transform)
        return unless @visible || @x.empty?

        box = transform.plot_box
        max_mag = [@mags.max || 1.0, 1e-12].max
        # Auto arrow length in pixels based on point density
        grid_n = Math.sqrt(@x.length).clamp(3.0, 25.0)
        max_arrow_px = @scale ? (box[:width] / @scale) : ([box[:width], box[:height]].min / (grid_n * 1.15))
        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)
        fallback_col = @color || transform.theme.color_at(0)

        @x.each_with_index do |xv, i|
          yv = @y[i]
          uv = @u[i]
          vv = @v[i]
          next unless transform.valid_point?(xv, yv) && uv.finite? && vv.finite?

          mag = @mags[i]
          next if mag < 1e-12

          px, py = transform.data_to_px(xv, yv)
          len_px = (mag / max_mag) * max_arrow_px
          ux = (uv / mag) * len_px
          uy = -(vv / mag) * len_px # screen y points down

          col = if @cmap
                  Color.colormap(@cmap, (mag - @vmin) / span)
                else
                  fallback_col
                end
          renderer.draw_arrow(px, py, px + ux, py + uy, color: col, stroke_width: @linewidth, alpha: @alpha)
        end
      end
    end

    # Stem / Lollipop plot (`ax.stem(x, y)`).
    class StemSeries < Base
      attr_reader :x, :y, :bottom, :color

      def initialize(x, y, color:, baseline_color: nil, marker: :solid_circle, markersize: 5.0,
                     linewidth: 1.6, bottom: 0.0, alpha: 1.0, label: nil, zorder: 3, tooltips: true)
        super(zorder: zorder, alpha: alpha, label: label)
        @x = x
        @y = y
        @color = Color.resolve(color)
        @baseline_color = baseline_color ? Color.resolve(baseline_color) : nil
        @marker = StyleParser.normalize_marker(marker) || :solid_circle
        @markersize = markersize.to_f
        @linewidth = linewidth.to_f
        @bottom = bottom.to_f
        @tooltips = tooltips
      end

      def zero_anchored?
        @bottom.zero?
      end

      def data_bounds
        xs = @x.select(&:finite?)
        ys = (@y + [@bottom]).select(&:finite?)
        return nil if xs.empty? || ys.empty?

        { xmin: xs.min, xmax: xs.max, ymin: ys.min, ymax: ys.max }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :line, color: @color, linewidth: @linewidth, linestyle: nil, marker: @marker }]
      end

      def draw(renderer, transform)
        return unless @visible || @x.empty?

        bx0, by = transform.data_to_px(@x.min, @bottom)
        bx1, _ = transform.data_to_px(@x.max, @bottom)
        renderer.draw_line(bx0, by, bx1, by,
                           stroke: @baseline_color || transform.theme.zero_line_color,
                           stroke_width: 1.1, alpha: 0.85)

        @x.each_with_index do |xv, i|
          yv = @y[i]
          next unless transform.valid_point?(xv, yv)

          px, py_top = transform.data_to_px(xv, yv)
          _, py_base = transform.data_to_px(xv, @bottom)
          renderer.draw_line(px, py_base, px, py_top, stroke: @color, stroke_width: @linewidth, alpha: @alpha)
          tip = @tooltips ? "#{@label ? "#{@label}: " : ""}(#{transform.format_x(xv)}, #{transform.format_y(yv)})" : nil
          renderer.draw_marker(px, py_top, shape: @marker, size: @markersize, color: @color, alpha: @alpha, tooltip: tip)
        end
      end
    end

    # Side-by-side Grouped Bar chart with automatic clustered spacing & optional bar value labels.
    class GroupedBarSeries < Base
      attr_reader :rows, :colors, :labels, :width, :show_values

      def initialize(rows, colors:, labels: nil, width: 0.78, inner_gap: 0.06,
                     edgecolor: nil, edgewidth: 0.7, alpha: 0.92, rx: 2.0,
                     show_values: false, value_fmt: nil, zorder: 2, tooltips: true)
        super(zorder: zorder, alpha: alpha)
        raise InvalidDataError, "grouped_bar data cannot be empty" if rows.nil? || rows.empty?

        @rows = rows.map { |r| Data.to_array(r).map(&:to_f) }
        @n_groups = @rows.first.length
        unless @rows.all? { |r| r.length == @n_groups }
          raise InvalidDataError, "All series in grouped_bar must have equal length"
        end

        @n_series = @rows.length
        @colors = colors.map { |c| Color.resolve(c) }
        @labels = labels
        @width = width.to_f
        @inner_gap = inner_gap.to_f
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
        @edgewidth = edgewidth.to_f
        @rx = rx.to_f
        @show_values = show_values
        @value_fmt = value_fmt
        @tooltips = tooltips
      end

      def zero_anchored?
        true
      end

      def data_bounds
        all = @rows.flatten.select(&:finite?)
        return nil if @n_groups.zero? || all.empty?

        {
          xmin: -@width / 2.0 - 0.1,
          xmax: (@n_groups - 1) + @width / 2.0 + 0.1,
          ymin: [0.0, all.min].min,
          ymax: [0.0, all.max].max
        }
      end

      def legend_entries
        return [] unless @labels

        @labels.each_with_index.map do |lbl, j|
          { label: lbl.to_s, kind: :patch, color: @colors[j % @colors.length], edgecolor: @edgecolor }
        end
      end

      def draw(renderer, transform)
        return unless @visible

        t = transform.theme
        slot_w = @width / @n_series.to_f
        bar_w = slot_w * (1.0 - @inner_gap)

        @n_groups.times do |g|
          group_left = g - @width / 2.0
          @rows.each_with_index do |row, j|
            val = row[g]
            next unless val.finite?

            cx = group_left + (j + 0.5) * slot_w
            x0, y0 = transform.data_to_px(cx - bar_w / 2.0, 0.0)
            x1, y1 = transform.data_to_px(cx + bar_w / 2.0, val)
            next unless x0.finite? && x1.finite? && y0.finite? && y1.finite?

            rx = [x0, x1].min
            ry = [y0, y1].min
            rw = (x1 - x0).abs
            rh = (y1 - y0).abs
            col = @colors[j % @colors.length]
            lbl = @labels ? @labels[j] : "Series #{j + 1}"
            tip = @tooltips ? "#{lbl}: #{Ticker.trim_float(val, 3)}" : nil
            renderer.bar_end = (y1 <= y0 ? :top : :bottom) if renderer.respond_to?(:bar_end=)

            renderer.draw_rect(
              rx, ry, rw, rh,
              fill: col, stroke: @edgecolor, stroke_width: @edgecolor ? @edgewidth : 0,
              alpha: @alpha, rx: @rx, tooltip: tip
            )

            next unless @show_values

            vtxt = if @value_fmt.respond_to?(:call)
                     @value_fmt.call(val).to_s
                   elsif @value_fmt.is_a?(String)
                     format(@value_fmt, val)
                   else
                     transform.format_y(val)
                   end
            vy = val >= 0 ? (ry - 4.5) : (ry + rh + 11.0)
            renderer.draw_text(rx + rw / 2.0, vy, vtxt, color: t.text_color, size: t.tick_size * 0.85,
                               weight: 600, anchor: :middle, tabular_nums: true)
          end
        end
      end
    end

    # Ordinary Least Squares (OLS) Linear/Polynomial Regression with exact 95% Confidence Band & R^2.
    class RegPlotSeries < Base
      attr_reader :x, :y, :order, :coefficients, :r_squared, :fit_x, :fit_y, :ci_low, :ci_high, :color

      def initialize(x, y, order: 1, ci: true, scatter: true, color:, line_color: nil,
                     linewidth: 2.3, markersize: 4.2, alpha: 0.78, label: nil, zorder: 3)
        super(zorder: zorder, alpha: alpha, label: label)
        pairs = Data.to_array(x).zip(Data.to_array(y)).filter_map do |xv, yv|
          xf = xv.to_f
          yf = yv.to_f
          [xf, yf] if xf.finite? && yf.finite?
        end
        raise InvalidDataError, "regplot requires at least 2 finite (x, y) pairs" if pairs.length < 2

        @x = pairs.map(&:first)
        @y = pairs.map(&:last)
        @order = [order.to_i, 1].max.clamp(1, [@x.length - 1, 6].min)
        @ci = ci
        @scatter = scatter
        @color = Color.resolve(color)
        @line_color = line_color ? Color.resolve(line_color) : @color
        @linewidth = linewidth.to_f
        @markersize = markersize.to_f

        fit_ols!
      end

      def data_bounds
        ys = @y + @fit_y + (@ci && @ci_low ? @ci_low + @ci_high : [])
        { xmin: @x.min, xmax: @x.max, ymin: ys.min, ymax: ys.max }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :line, color: @line_color, linewidth: @linewidth, linestyle: nil }]
      end

      def draw(renderer, transform)
        return unless @visible

        # 95% confidence band
        if @ci && @ci_low && @ci_high
          upper = @fit_x.each_with_index.map { |xv, i| transform.data_to_px(xv, @ci_high[i]) }
          lower = @fit_x.each_with_index.map { |xv, i| transform.data_to_px(xv, @ci_low[i]) }
          renderer.draw_polygon(upper + lower.reverse, fill: @line_color, stroke: nil, alpha: 0.16)
        end

        # Raw observations
        if @scatter
          @x.each_with_index do |xv, i|
            px, py = transform.data_to_px(xv, @y[i])
            tip = "(#{transform.format_x(xv)}, #{transform.format_y(@y[i])})"
            renderer.draw_marker(px, py, shape: :solid_circle, size: @markersize, color: @color, alpha: @alpha, tooltip: tip)
          end
        end

        # Fitted regression curve
        pts = @fit_x.each_with_index.map { |xv, i| transform.data_to_px(xv, @fit_y[i]) }
        renderer.draw_polyline(pts, stroke: @line_color, stroke_width: @linewidth, alpha: 1.0)
      end

      private

      def fit_ols!
        n = @x.length
        p_dim = @order + 1
        # Center & scale x for numerical stability on higher-order polynomials
        @x_mean = @x.sum / n.to_f
        @x_scale = [@x.map { |v| (v - @x_mean).abs }.max, 1e-12].max
        xs_norm = @x.map { |v| (v - @x_mean) / @x_scale }

        # Build normal equations (X^T X) beta = X^T y
        xtx = Array.new(p_dim) { Array.new(p_dim, 0.0) }
        xty = Array.new(p_dim, 0.0)
        n.times do |i|
          row = Array.new(p_dim) { |k| xs_norm[i]**k }
          p_dim.times do |r|
            xty[r] += row[r] * @y[i]
            p_dim.times { |c| xtx[r][c] += row[r] * row[c] }
          end
        end

        @coefficients = MathHelpers.solve_linear_system(xtx, xty) || Array.new(p_dim, 0.0)
        cov_inv = MathHelpers.invert_matrix(xtx)

        # Compute R^2 and residual variance
        y_mean = @y.sum / n.to_f
        ss_tot = @y.sum { |v| (v - y_mean)**2 }
        ss_res = 0.0
        n.times do |i|
          yhat = eval_poly(xs_norm[i])
          ss_res += (@y[i] - yhat)**2
        end
        r2 = ss_tot < 1e-15 ? 1.0 : (1.0 - ss_res / ss_tot)
        @r_squared = r2.finite? ? r2.clamp(0.0, 1.0) : 0.0
        dof = [n - p_dim, 1].max
        s2 = ss_res / dof.to_f
        # Student-t critical value approximation for 95% two-sided CI
        t_crit = dof <= 5 ? 2.57 : (dof <= 15 ? 2.13 : 1.96)

        xmin, xmax = @x.minmax
        steps = 80
        @fit_x = Array.new(steps) { |i| xmin + (xmax - xmin) * i / (steps - 1).to_f }
        @fit_y = []
        @ci_low = []
        @ci_high = []

        @fit_x.each do |xv|
          xn = (xv - @x_mean) / @x_scale
          yh = eval_poly(xn)
          @fit_y << yh
          if cov_inv && n > p_dim
            v = Array.new(p_dim) { |k| xn**k }
            quad = 0.0
            p_dim.times do |r|
              p_dim.times { |c| quad += v[r] * cov_inv[r][c] * v[c] }
            end
            se = Math.sqrt([s2 * quad, 0.0].max)
            @ci_low << (yh - t_crit * se)
            @ci_high << (yh + t_crit * se)
          else
            @ci_low << yh
            @ci_high << yh
          end
        end
      end

      def eval_poly(xn)
        sum = 0.0
        @coefficients.each_with_index { |c, k| sum += c * (xn**k) }
        sum
      end
    end

    # Horizontal Broken Bars / Gantt Timeline chart (`ax.broken_barh(xranges, yrange)`).
    class BrokenBarhSeries < Base
      attr_reader :xranges, :yrange, :colors

      def initialize(xranges, yrange, color:, edgecolor: nil, edgewidth: 0.8,
                     bar_labels: nil, alpha: 0.92, rx: 3.0, label: nil, zorder: 2, tooltips: true)
        super(zorder: zorder, alpha: alpha, label: label)
        @xranges = xranges.map do |start, width|
          s = Scale::DateTime.temporal?(start) ? Scale::DateTime.to_epoch(start) : start.to_f
          w = width.to_f
          [s, w]
        end
        @yrange = [yrange[0].to_f, yrange[1].to_f]
        @colors = color.is_a?(Array) ? color.map { |c| Color.resolve(c) } : [Color.resolve(color)]
        raise InvalidStyleError, "broken_barh color: list is empty" if @colors.empty?
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
        @edgewidth = edgewidth.to_f
        @bar_labels = bar_labels
        @rx = rx.to_f
        @tooltips = tooltips
      end

      def data_bounds
        return nil if @xranges.empty?

        xs = @xranges.flat_map { |s, w| [s, s + w] }
        { xmin: xs.min, xmax: xs.max, ymin: @yrange[0] - 0.3, ymax: @yrange[0] + @yrange[1] + 0.3 }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :patch, color: @colors.first, edgecolor: @edgecolor }]
      end

      def draw(renderer, transform)
        return unless @visible

        y0_data = @yrange[0]
        y1_data = @yrange[0] + @yrange[1]

        @xranges.each_with_index do |(start, w), i|
          x0, py0 = transform.data_to_px(start, y0_data)
          x1, py1 = transform.data_to_px(start + w, y1_data)
          rx = [x0, x1].min
          ry = [py0, py1].min
          rw = (x1 - x0).abs
          rh = (py1 - py0).abs
          col = @colors[i % @colors.length]
          blbl = @bar_labels && @bar_labels[i]
          tip = if @tooltips
                  prefix = blbl || @label || "Span #{i + 1}"
                  "#{prefix}: #{transform.format_x(start)} -> #{transform.format_x(start + w)}"
                end

          renderer.draw_rect(
            rx, ry, rw, rh,
            fill: col, stroke: @edgecolor, stroke_width: @edgecolor ? @edgewidth : 0,
            alpha: @alpha, rx: @rx, tooltip: tip
          )

          if blbl && rw > blbl.to_s.length * 6.5 + 8.0
            renderer.draw_text(
              rx + rw / 2.0, ry + rh / 2.0, blbl.to_s,
              color: Color.accessible_text_on(col), size: 10.0, weight: 600,
              anchor: :middle, baseline: :central
            )
          end
        end
      end
    end

    # Empirical Cumulative Distribution Function (ECDF / Survival step plot).
    class EcdfSeries < Base
      attr_reader :x, :y, :color

      def initialize(values, color:, complementary: false, linewidth: 2.2,
                     alpha: 1.0, label: nil, zorder: 3)
        super(zorder: zorder, alpha: alpha, label: label)
        sorted = Data.to_array(values).compact.map(&:to_f).select(&:finite?).sort
        raise InvalidDataError, "ecdf requires at least 1 finite value" if sorted.empty?

        n = sorted.length.to_f
        @x = [sorted.first] + sorted
        probs = [0.0] + (1..sorted.length).map { |i| i / n }
        @y = complementary ? probs.map { |p| 1.0 - p } : probs
        @color = Color.resolve(color)
        @linewidth = linewidth.to_f
      end

      def data_bounds
        { xmin: @x.first, xmax: @x.last, ymin: 0.0, ymax: 1.0 }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :line, color: @color, linewidth: @linewidth, linestyle: nil }]
      end

      def direct_label_anchor(transform)
        return nil if @label.nil? || @label.to_s.empty? || !@visible

        px, py = transform.data_to_px(@x.last, @y.last)
        { x: px, y: py, label: @label.to_s, color: @color }
      end

      def draw(renderer, transform)
        return unless @visible || @x.length < 2

        pts = []
        @x.each_with_index do |xv, i|
          if i > 0
            pts << transform.data_to_px(xv, @y[i - 1])
          end
          pts << transform.data_to_px(xv, @y[i])
        end
        renderer.draw_polyline(pts, stroke: @color, stroke_width: @linewidth, alpha: @alpha)
      end
    end
  end
end
