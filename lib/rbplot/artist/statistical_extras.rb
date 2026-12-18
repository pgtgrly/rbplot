# frozen_string_literal: true

require_relative "base"
require_relative "advanced_primitives"
require_relative "../color"
require_relative "../data"

module Rbplot
  module Artist
    # Overlapping Ridgeline (Joyplot) distribution chart using pure-Ruby Silverman Gaussian KDE.
    class RidgelineSeries < Base
      attr_reader :labels, :kdes, :baselines, :colors

      def initialize(groups, labels: nil, colors: nil, cmap: nil, overlap: 0.55,
                     bw: :silverman, linewidth: 1.8, alpha: 0.78, zorder: 2)
        super(zorder: zorder, alpha: alpha)
        if groups.is_a?(Hash)
          @labels = groups.keys.map(&:to_s)
          datasets = groups.values
        else
          datasets = groups
          @labels = labels ? labels.map(&:to_s) : (1..datasets.length).map { |i| "Group #{i}" }
        end
        raise InvalidDataError, "ridgeline requires at least one dataset" if datasets.empty?

        all_vals = datasets.flat_map { |d| Data.to_array(d).compact.map(&:to_f).select(&:finite?) }
        raise InvalidDataError, "ridgeline requires finite numeric values" if all_vals.length < 2

        lo, hi = all_vals.minmax
        pad = (hi - lo).abs < 1e-9 ? 1.0 : (hi - lo) * 0.12
        range = [lo - pad, hi + pad]

        @kdes = datasets.map { |ds| MathHelpers.gaussian_kde(ds, gridsize: 72, bw: bw, range: range) }
        @overlap = overlap.to_f.clamp(0.0, 0.85)
        @step = 1.0 - @overlap
        @baselines = (0...@kdes.length).map { |i| i * @step }
        @linewidth = linewidth.to_f

        n = @kdes.length
        @colors = if cmap
                    (0...n).map { |i| Color.colormap(cmap, n == 1 ? 0.5 : i.to_f / (n - 1)) }
                  elsif colors
                    colors.map { |c| Color.resolve(c) }
                  else
                    Color.oklch_ramp(195, steps: [n, 3].max, light_range: 0.42..0.72)
                  end
      end

      def data_bounds
        xs = @kdes.first[:x]
        { xmin: xs.first, xmax: xs.last, ymin: -0.05, ymax: @baselines.last + 1.12 }
      end

      def draw(renderer, transform)
        return unless @visible

        t = transform.theme
        global_max = @kdes.map { |k| k[:y].max.to_f }.max
        global_max = 1.0 if global_max <= 1e-12

        # Draw back-to-front (top ridge first, bottom ridge last) so foreground ridges cleanly occlude behind
        (@kdes.length - 1).downto(0) do |i|
          kde = @kdes[i]
          base_y = @baselines[i]
          col = @colors[i % @colors.length]
          outline = Color.blend(col, t.title_color, 0.28)

          curve_pts = kde[:x].each_with_index.map do |xv, j|
            yv = base_y + (kde[:y][j] / global_max) * 0.96
            transform.data_to_px(xv, yv)
          end
          b_left = transform.data_to_px(kde[:x].first, base_y)
          b_right = transform.data_to_px(kde[:x].last, base_y)

          # Opaque canvas mask behind ridge for crisp joyplot layering
          poly = curve_pts + [b_right, b_left]
          renderer.draw_polygon(poly, fill: t.axes_facecolor, stroke: nil, alpha: 1.0)
          renderer.draw_polygon(poly, fill: col, stroke: nil, alpha: @alpha)
          renderer.draw_polyline(curve_pts, stroke: outline, stroke_width: @linewidth, alpha: 0.96)
          renderer.draw_line(b_left[0], b_left[1], b_right[0], b_right[1],
                             stroke: t.spine_color, stroke_width: 0.75, alpha: 0.8)
        end
      end
    end

    # 2D Vector Field Streamlines via pure-Ruby 4th-order Runge-Kutta (RK4) integration.
    class StreamplotSeries < Base
      attr_reader :xs, :ys, :u, :v, :cmap, :vmin, :vmax

      def initialize(x, y, u, v, density: 1.0, color: nil, cmap: nil,
                     linewidth: 1.4, arrow_size: 1.0, alpha: 0.92, zorder: 3)
        super(zorder: zorder, alpha: alpha)
        @xs, @ys, @u = MathHelpers.normalize_grid(x, y, u)
        _, _, @v = MathHelpers.normalize_grid(x, y, v)
        @density = density.to_f.clamp(0.4, 2.5)
        @color = color ? Color.resolve(color) : nil
        @cmap = cmap ? cmap.to_sym : nil
        @linewidth = linewidth.to_f
        @arrow_size = arrow_size.to_f

        mags = []
        @u.each_with_index do |row, r|
          row.each_with_index { |uv, c| mags << Math.hypot(uv, @v[r][c]) }
        end
        @vmin = mags.min || 0.0
        @vmax = mags.max || 1.0
        @vmax = @vmin + 1.0 if (@vmax - @vmin).abs < 1e-12
      end

      def colormapped?
        !@cmap.nil?
      end

      def data_bounds
        { xmin: @xs.min, xmax: @xs.max, ymin: @ys.min, ymax: @ys.max }
      end

      def draw(renderer, transform)
        return unless @visible

        xmin, xmax = @xs.minmax
        ymin, ymax = @ys.minmax
        xspan = (xmax - xmin).abs < 1e-12 ? 1.0 : (xmax - xmin)
        yspan = (ymax - ymin).abs < 1e-12 ? 1.0 : (ymax - ymin)

        mask_n = (22 * @density).round.clamp(12, 40)
        occupied = Array.new(mask_n) { Array.new(mask_n, false) }
        seed_n = (10 * @density).round.clamp(6, 18)
        ds = [xspan, yspan].min / (mask_n * 2.4)
        fallback_col = @color || transform.theme.color_at(0)
        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)

        # Spiral-like interior seed points for clean uniform streamline distribution
        (0...seed_n).each do |sy|
          (0...seed_n).each do |sx|
            x0 = xmin + (sx + 0.5) / seed_n.to_f * xspan
            y0 = ymin + (sy + 0.5) / seed_n.to_f * yspan
            mc = ((x0 - xmin) / xspan * (mask_n - 1)).round.clamp(0, mask_n - 1)
            mr = ((y0 - ymin) / yspan * (mask_n - 1)).round.clamp(0, mask_n - 1)
            next if occupied[mr][mc]

            fwd = integrate(x0, y0, 1.0, ds, xmin, xmax, ymin, ymax, occupied, mask_n)
            bwd = integrate(x0, y0, -1.0, ds, xmin, xmax, ymin, ymax, occupied, mask_n)
            stream = bwd.reverse[0...-1] + fwd
            next if stream.length < 4

            # Mark occupancy cells along accepted streamline
            stream.each do |px, py, _|
              c = ((px - xmin) / xspan * (mask_n - 1)).round.clamp(0, mask_n - 1)
              r = ((py - ymin) / yspan * (mask_n - 1)).round.clamp(0, mask_n - 1)
              occupied[r][c] = true
            end

            avg_mag = stream.sum { |p| p[2] } / stream.length.to_f
            col = @cmap ? Color.colormap(@cmap, (avg_mag - @vmin) / span) : fallback_col
            pts = stream.map { |px, py, _| transform.data_to_px(px, py) }
            renderer.draw_polyline(pts, stroke: col, stroke_width: @linewidth, alpha: @alpha)

            # Mid-stream directional arrowhead
            mid = pts.length / 2
            if mid > 0 && mid < pts.length
              p0 = pts[mid - 1]
              p1 = pts[mid]
              dx = p1[0] - p0[0]
              dy = p1[1] - p0[1]
              len = Math.hypot(dx, dy)
              if len > 0.5
                ux = dx / len
                uy = dy / len
                arrow_len = 8.0 * @arrow_size
                renderer.draw_arrow(p1[0] - ux * arrow_len, p1[1] - uy * arrow_len, p1[0], p1[1],
                                    color: col, stroke_width: @linewidth, alpha: @alpha)
              end
            end
          end
        end
      end

      private

      def integrate(x0, y0, dir, ds, xmin, xmax, ymin, ymax, occupied, mask_n)
        pts = []
        x = x0
        y = y0
        xspan = xmax - xmin
        yspan = ymax - ymin
        start_c = ((x - xmin) / xspan * (mask_n - 1)).round.clamp(0, mask_n - 1)
        start_r = ((y - ymin) / yspan * (mask_n - 1)).round.clamp(0, mask_n - 1)
        last_cell = [start_r, start_c]

        85.times do
          u1, v1, m1 = sample_velocity(x, y)
          break if m1 < 1e-9

          pts << [x, y, m1]
          # Normalized RK4 step along velocity direction
          k1x = dir * u1 / m1
          k1y = dir * v1 / m1

          u2, v2, m2 = sample_velocity(x + 0.5 * ds * k1x, y + 0.5 * ds * k1y)
          break if m2 < 1e-9

          k2x = dir * u2 / m2
          k2y = dir * v2 / m2

          u3, v3, m3 = sample_velocity(x + 0.5 * ds * k2x, y + 0.5 * ds * k2y)
          break if m3 < 1e-9

          k3x = dir * u3 / m3
          k3y = dir * v3 / m3

          u4, v4, m4 = sample_velocity(x + ds * k3x, y + ds * k3y)
          break if m4 < 1e-9

          k4x = dir * u4 / m4
          k4y = dir * v4 / m4

          nx = x + (ds / 6.0) * (k1x + 2.0 * k2x + 2.0 * k3x + k4x)
          ny = y + (ds / 6.0) * (k1y + 2.0 * k2y + 2.0 * k3y + k4y)
          break if nx < xmin || nx > xmax || ny < ymin || ny > ymax

          cell = [
            ((ny - ymin) / yspan * (mask_n - 1)).round.clamp(0, mask_n - 1),
            ((nx - xmin) / xspan * (mask_n - 1)).round.clamp(0, mask_n - 1)
          ]
          break if cell != last_cell && occupied[cell[0]][cell[1]]

          last_cell = cell
          x = nx
          y = ny
        end
        pts
      end

      # Bilinear interpolation of (u, v) on the regular grid.
      def sample_velocity(x, y)
        nx = @xs.length
        ny = @ys.length
        fx = ((x - @xs.first) / (@xs.last - @xs.first) * (nx - 1)).clamp(0.0, (nx - 1.0001))
        fy = ((y - @ys.first) / (@ys.last - @ys.first) * (ny - 1)).clamp(0.0, (ny - 1.0001))
        c0 = fx.floor
        r0 = fy.floor
        tx = fx - c0
        ty = fy - r0

        u_val = bilerp(@u[r0][c0], @u[r0][c0 + 1], @u[r0 + 1][c0], @u[r0 + 1][c0 + 1], tx, ty)
        v_val = bilerp(@v[r0][c0], @v[r0][c0 + 1], @v[r0 + 1][c0], @v[r0 + 1][c0 + 1], tx, ty)
        [u_val, v_val, Math.hypot(u_val, v_val)]
      end

      def bilerp(q00, q10, q01, q11, tx, ty)
        a = q00 + (q10 - q00) * tx
        b = q01 + (q11 - q01) * tx
        a + (b - a) * ty
      end
    end
  end
end
