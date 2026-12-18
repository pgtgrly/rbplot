# frozen_string_literal: true

require_relative "base"
require_relative "advanced_primitives"
require_relative "../color"
require_relative "../data"
require_relative "../ticker"

module Rbplot
  module Artist
    # Pure-Ruby 3D perspective/isometric camera projection & painter's-algorithm engine
    # matching Matplotlib's `mpl_toolkits.mplot3d` across all 6 Rbplot backends.
    module Projection3D
      # Immutable 3D camera transform mapping `(x, y, z)` -> `[px, py, depth]`.
      class Transform3D
        attr_reader :plot_box, :xlim, :ylim, :zlim, :elev, :azim, :theme,
                    :xformatter, :yformatter, :zformatter

        def initialize(plot_box:, xlim:, ylim:, zlim:, elev: 28.0, azim: -58.0,
                       theme:, xformatter: :auto, yformatter: :auto, zformatter: :auto)
          @plot_box = plot_box
          @xlim = [xlim[0].to_f, xlim[1].to_f]
          @ylim = [ylim[0].to_f, ylim[1].to_f]
          @zlim = [zlim[0].to_f, zlim[1].to_f]
          @elev = elev.to_f
          @azim = azim.to_f
          @theme = theme
          @xformatter = xformatter
          @yformatter = yformatter
          @zformatter = zformatter

          @xspan = (@xlim[1] - @xlim[0]).abs < 1e-12 ? 1.0 : (@xlim[1] - @xlim[0])
          @yspan = (@ylim[1] - @ylim[0]).abs < 1e-12 ? 1.0 : (@ylim[1] - @ylim[0])
          @zspan = (@zlim[1] - @zlim[0]).abs < 1e-12 ? 1.0 : (@zlim[1] - @zlim[0])

          e_rad = @elev * Math::PI / 180.0
          a_rad = @azim * Math::PI / 180.0
          ce = Math.cos(e_rad)
          se = Math.sin(e_rad)
          ca = Math.cos(a_rad)
          sa = Math.sin(a_rad)

          # Orthonormal camera basis (fwd points FROM origin TO viewer)
          @fwd   = [ce * ca, ce * sa, se]
          @right = [-sa, ca, 0.0]
          @up    = [-se * ca, -se * sa, ce]

          @cx = plot_box[:x] + plot_box[:width] * 0.5
          @cy = plot_box[:y] + plot_box[:height] * 0.52
          @scale = [plot_box[:width], plot_box[:height]].min * 0.56
          @cam_dist = 6.2
        end

        def polar?
          false
        end

        def three_d?
          true
        end

        def fwd_vector
          @fwd
        end

        # Normalizes `(x, y, z)` into `[-0.5, 0.5]^3`.
        def normalize(x, y, z)
          [
            (x.to_f - @xlim[0]) / @xspan - 0.5,
            (y.to_f - @ylim[0]) / @yspan - 0.5,
            (z.to_f - @zlim[0]) / @zspan - 0.5
          ]
        end

        # Projects `(x, y, z)` returning `[px, py, depth]` where larger depth is closer to viewer.
        def project(x, y, z)
          nx, ny, nz = normalize(x, y, z)
          project_unit(nx, ny, nz)
        end

        def project_unit(nx, ny, nz)
          u = nx * @right[0] + ny * @right[1] + nz * @right[2]
          v = nx * @up[0]    + ny * @up[1]    + nz * @up[2]
          d = nx * @fwd[0]   + ny * @fwd[1]   + nz * @fwd[2]
          persp = @cam_dist / [@cam_dist - d, 1.0].max
          [@cx + u * @scale * persp, @cy - v * @scale * persp, d]
        end

        def format_x(v)
          Ticker.format_number(v, style: @xformatter)
        end

        def format_y(v)
          Ticker.format_number(v, style: @yformatter)
        end

        def format_z(v)
          Ticker.format_number(v, style: @zformatter)
        end
      end

      # Draws the 3 visible back panes, gridlines, ticks, and axis labels of the 3D unit cube.
      module BoxRenderer
        module_function

        def draw_cube(renderer, t3d, xlabel:, ylabel:, zlabel:, font_family:)
          t = t3d.theme
          fwd = t3d.fwd_vector
          # Pick the back face on each axis (opposite to viewer sign)
          bx = fwd[0] >= 0 ? -0.5 : 0.5
          by = fwd[1] >= 0 ? -0.5 : 0.5
          bz = fwd[2] >= 0 ? -0.5 : 0.5
          fx = -bx
          fy = -by
          fz = -bz

          pane_fill = Color.blend(t.axes_facecolor, t.grid_color, 0.28)
          grid_col = t.grid_color
          edge_col = t.spine_color

          # Three back panes (floor/ceiling, x-back wall, y-back wall)
          panes = [
            [[bx, by, bz], [fx, by, bz], [fx, fy, bz], [bx, fy, bz]],
            [[bx, by, bz], [bx, fy, bz], [bx, fy, fz], [bx, by, fz]],
            [[bx, by, bz], [fx, by, bz], [fx, by, fz], [bx, by, fz]]
          ]
          panes.each do |quad|
            pts = quad.map { |p| t3d.project_unit(*p)[0, 2] }
            renderer.draw_polygon(pts, fill: pane_fill, stroke: edge_col, stroke_width: 0.75, alpha: 0.55)
          end

          xticks = Ticker.linear_ticks(t3d.xlim[0], t3d.xlim[1], target_count: 5)
          yticks = Ticker.linear_ticks(t3d.ylim[0], t3d.ylim[1], target_count: 5)
          zticks = Ticker.linear_ticks(t3d.zlim[0], t3d.zlim[1], target_count: 5)

          xspan = (t3d.xlim[1] - t3d.xlim[0]).abs < 1e-12 ? 1.0 : (t3d.xlim[1] - t3d.xlim[0])
          yspan = (t3d.ylim[1] - t3d.ylim[0]).abs < 1e-12 ? 1.0 : (t3d.ylim[1] - t3d.ylim[0])
          zspan = (t3d.zlim[1] - t3d.zlim[0]).abs < 1e-12 ? 1.0 : (t3d.zlim[1] - t3d.zlim[0])

          # Gridlines & ticks along X
          xticks.each do |xv|
            nx = (xv - t3d.xlim[0]) / xspan - 0.5
            next if nx < -0.501 || nx > 0.501

            draw_unit_line(renderer, t3d, [nx, by, bz], [nx, fy, bz], grid_col, 0.7)
            draw_unit_line(renderer, t3d, [nx, by, bz], [nx, by, fz], grid_col, 0.7)
            p0 = t3d.project_unit(nx, fy, bz)
            p1 = t3d.project_unit(nx, fy + (fy > 0 ? 0.08 : -0.08), bz)
            renderer.draw_text(p1[0], p1[1] + 5.0, t3d.format_x(xv), color: t.axis_color,
                               size: t.tick_size * 0.9, anchor: :middle, family: font_family, tabular_nums: true)
            renderer.draw_line(p0[0], p0[1], p1[0], p1[1], stroke: edge_col, stroke_width: 0.75)
          end

          # Gridlines & ticks along Y
          yticks.each do |yv|
            ny = (yv - t3d.ylim[0]) / yspan - 0.5
            next if ny < -0.501 || ny > 0.501

            draw_unit_line(renderer, t3d, [bx, ny, bz], [fx, ny, bz], grid_col, 0.7)
            draw_unit_line(renderer, t3d, [bx, ny, bz], [bx, ny, fz], grid_col, 0.7)
            p0 = t3d.project_unit(fx, ny, bz)
            p1 = t3d.project_unit(fx + (fx > 0 ? 0.08 : -0.08), ny, bz)
            renderer.draw_text(p1[0], p1[1] + 5.0, t3d.format_y(yv), color: t.axis_color,
                               size: t.tick_size * 0.9, anchor: :middle, family: font_family, tabular_nums: true)
            renderer.draw_line(p0[0], p0[1], p1[0], p1[1], stroke: edge_col, stroke_width: 0.75)
          end

          # Gridlines & ticks along Z
          zticks.each do |zv|
            nz = (zv - t3d.zlim[0]) / zspan - 0.5
            next if nz < -0.501 || nz > 0.501

            draw_unit_line(renderer, t3d, [bx, by, nz], [fx, by, nz], grid_col, 0.7)
            draw_unit_line(renderer, t3d, [bx, by, nz], [bx, fy, nz], grid_col, 0.7)
            p0 = t3d.project_unit(bx, fy, nz)
            p1 = t3d.project_unit(bx, fy + (fy > 0 ? 0.06 : -0.06), nz)
            side_anchor = p1[0] >= p0[0] ? :start : :end
            offset_x = side_anchor == :start ? 4.0 : -4.0
            renderer.draw_text(p1[0] + offset_x, p1[1], t3d.format_z(zv), color: t.axis_color,
                               size: t.tick_size * 0.9, anchor: side_anchor, baseline: :central,
                               family: font_family, tabular_nums: true)
            renderer.draw_line(p0[0], p0[1], p1[0], p1[1], stroke: edge_col, stroke_width: 0.75)
          end

          # Axis labels outside outer cube edges
          if xlabel && !xlabel.empty?
            lp = t3d.project_unit(0.0, fy + (fy > 0 ? 0.24 : -0.24), bz - 0.04)
            renderer.draw_text(lp[0], lp[1] + 8.0, xlabel, color: t.text_color, size: t.label_size,
                               weight: 600, anchor: :middle, family: font_family)
          end
          if ylabel && !ylabel.empty?
            lp = t3d.project_unit(fx + (fx > 0 ? 0.24 : -0.24), 0.0, bz - 0.04)
            renderer.draw_text(lp[0], lp[1] + 8.0, ylabel, color: t.text_color, size: t.label_size,
                               weight: 600, anchor: :middle, family: font_family)
          end
          if zlabel && !zlabel.empty?
            lp = t3d.project_unit(bx, fy + (fy > 0 ? 0.24 : -0.24), 0.0)
            renderer.draw_text(lp[0], lp[1] - 6.0, zlabel, color: t.text_color, size: t.label_size,
                               weight: 600, anchor: :middle, family: font_family)
          end
        end

        def draw_unit_line(renderer, t3d, a, b, color, width)
          p0 = t3d.project_unit(*a)
          p1 = t3d.project_unit(*b)
          renderer.draw_line(p0[0], p0[1], p1[0], p1[1], stroke: color, stroke_width: width, alpha: 0.8)
        end
      end

      # 3D Polyline curve (`ax.plot3d(x, y, z)`).
      class Line3DSeries < Base
        attr_reader :x, :y, :z, :color

        def initialize(x, y, z, color:, linewidth: 2.0, linestyle: :solid, marker: nil,
                       markersize: 3.6, alpha: 1.0, label: nil, zorder: 3)
          super(zorder: zorder, alpha: alpha, label: label)
          @x = Data.to_array(x).map(&:to_f)
          @y = Data.to_array(y).map(&:to_f)
          @z = Data.to_array(z).map(&:to_f)
          unless @x.length == @y.length && @y.length == @z.length
            raise InvalidDataError, "plot3d requires equal-length x, y, z arrays"
          end

          @color = Color.resolve(color)
          @linewidth = linewidth.to_f
          @linestyle = StyleParser.normalize_linestyle(linestyle)
          @marker = StyleParser.normalize_marker(marker)
          @markersize = markersize.to_f
        end

        def data_bounds
          xs = @x.select(&:finite?)
          ys = @y.select(&:finite?)
          zs = @z.select(&:finite?)
          return nil if xs.empty? || ys.empty? || zs.empty?

          { xmin: xs.min, xmax: xs.max, ymin: ys.min, ymax: ys.max, zmin: zs.min, zmax: zs.max }
        end

        def legend_entries
          return [] if @label.nil? || @label.to_s.empty?

          [{ label: @label.to_s, kind: :line, color: @color, linewidth: @linewidth, linestyle: @linestyle, marker: @marker }]
        end

        def collect_3d_primitives(t3d, queue)
          return unless @visible || @x.length < 2

          projected = @x.each_with_index.filter_map do |xv, i|
            yv = @y[i]
            zv = @z[i]
            t3d.project(xv, yv, zv) if xv.finite? && yv.finite? && zv.finite?
          end
          projected.each_cons(2) do |p0, p1|
            depth = (p0[2] + p1[2]) * 0.5
            queue << [depth, lambda { |r|
              r.draw_line(p0[0], p0[1], p1[0], p1[1], stroke: @color, stroke_width: @linewidth,
                          dasharray: @linestyle, alpha: @alpha)
            }]
          end
          if @marker
            projected.each do |pt|
              queue << [pt[2] + 0.001, lambda { |r|
                r.draw_marker(pt[0], pt[1], shape: @marker, size: @markersize, color: @color, alpha: @alpha)
              }]
            end
          end
        end
      end

      # 3D Scatter plot (`ax.scatter3d(x, y, z, c:, cmap:, s:)`).
      class Scatter3DSeries < Base
        attr_reader :x, :y, :z, :color, :cmap, :vmin, :vmax

        def initialize(x, y, z, color:, c: nil, cmap: :viridis, s: 4.5, marker: :solid_circle,
                       depthshade: true, alpha: 0.9, label: nil, zorder: 3)
          super(zorder: zorder, alpha: alpha, label: label)
          @x = Data.to_array(x).map(&:to_f)
          @y = Data.to_array(y).map(&:to_f)
          @z = Data.to_array(z).map(&:to_f)
          unless @x.length == @y.length && @y.length == @z.length
            raise InvalidDataError, "scatter3d requires equal-length x, y, z arrays"
          end

          @color = Color.resolve(color)
          @cmap = cmap.to_sym
          @sizes = s.is_a?(Array) ? s.map(&:to_f) : Array.new(@x.length, s.to_f)
          @marker = StyleParser.normalize_marker(marker) || :solid_circle
          @depthshade = depthshade
          if c.is_a?(Array) && c.all? { |v| v.is_a?(Numeric) }
            @cvalues = c.map(&:to_f)
            @vmin, @vmax = @cvalues.select(&:finite?).minmax
            @vmin ||= 0.0
            @vmax ||= 1.0
          else
            @cvalues = nil
          end
        end

        def colormapped?
          !@cvalues.nil?
        end

        def data_bounds
          xs = @x.select(&:finite?)
          ys = @y.select(&:finite?)
          zs = @z.select(&:finite?)
          return nil if xs.empty? || ys.empty? || zs.empty?

          { xmin: xs.min, xmax: xs.max, ymin: ys.min, ymax: ys.max, zmin: zs.min, zmax: zs.max }
        end

        def legend_entries
          return [] if @label.nil? || @label.to_s.empty?

          [{ label: @label.to_s, kind: :marker, color: @cvalues ? Color.colormap(@cmap, 0.65) : @color, marker: @marker }]
        end

        def collect_3d_primitives(t3d, queue)
          return unless @visible

          span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin) if @cvalues
          @x.each_with_index do |xv, i|
            yv = @y[i]
            zv = @z[i]
            next unless xv.finite? && yv.finite? && zv.finite?

            px, py, depth = t3d.project(xv, yv, zv)
            col = @cvalues ? Color.colormap(@cmap, (@cvalues[i] - @vmin) / span) : @color
            eff_alpha = @depthshade ? (@alpha * (0.55 + 0.45 * ((depth + 0.85) / 1.7).clamp(0.0, 1.0))) : @alpha
            sz = @sizes[i] || 4.5
            tip = "(#{t3d.format_x(xv)}, #{t3d.format_y(yv)}, #{t3d.format_z(zv)})"
            queue << [depth, lambda { |r|
              r.draw_marker(px, py, shape: @marker, size: sz, color: col, alpha: eff_alpha, tooltip: tip)
            }]
          end
        end
      end

      # 3D Colormapped Shaded Surface (`ax.plot_surface(x, y, z, cmap:)`).
      class Surface3DSeries < Base
        attr_reader :xs, :ys, :z, :cmap, :vmin, :vmax

        def initialize(x, y, z, cmap: :viridis, edgecolor: nil, edgewidth: 0.45,
                       shade: true, alpha: 0.94, vmin: nil, vmax: nil, zorder: 2)
          super(zorder: zorder, alpha: alpha)
          @xs, @ys, @z = MathHelpers.normalize_grid(x, y, z)
          @cmap = cmap.to_sym
          @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
          @edgewidth = edgewidth.to_f
          @shade = shade
          vals = @z.flatten.select(&:finite?)
          @vmin = vmin ? vmin.to_f : (vals.min || 0.0)
          @vmax = vmax ? vmax.to_f : (vals.max || 1.0)
          @vmax = @vmin + 1.0 if (@vmax - @vmin).abs < 1e-12
        end

        def colormapped?
          true
        end

        def auto_colorbar?
          true
        end

        def data_bounds
          { xmin: @xs.min, xmax: @xs.max, ymin: @ys.min, ymax: @ys.max, zmin: @vmin, zmax: @vmax }
        end

        def collect_3d_primitives(t3d, queue)
          return unless @visible

          ny = @ys.length
          nx = @xs.length
          span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)
          # Soft directional studio light vector
          light = [0.42, -0.58, 0.70]

          (0...(ny - 1)).each do |r|
            y0 = @ys[r]
            y1 = @ys[r + 1]
            (0...(nx - 1)).each do |c|
              z00 = @z[r][c]
              z10 = @z[r][c + 1]
              z11 = @z[r + 1][c + 1]
              z01 = @z[r + 1][c]
              next unless z00.finite? && z10.finite? && z11.finite? && z01.finite?

              x0 = @xs[c]
              x1 = @xs[c + 1]
              p00 = t3d.project(x0, y0, z00)
              p10 = t3d.project(x1, y0, z10)
              p11 = t3d.project(x1, y1, z11)
              p01 = t3d.project(x0, y1, z01)

              depth = (p00[2] + p10[2] + p11[2] + p01[2]) * 0.25
              z_avg = (z00 + z10 + z11 + z01) * 0.25
              base_col = Color.colormap(@cmap, (z_avg - @vmin) / span)

              fill_col = if @shade
                           shade_quad(base_col, t3d, x0, x1, y0, y1, z00, z10, z01, light)
                         else
                           base_col
                         end
              stroke_col = @edgecolor || Color.blend(fill_col, "#18181b", 0.16)
              pts = [p00[0, 2], p10[0, 2], p11[0, 2], p01[0, 2]]
              queue << [depth, lambda { |ren|
                ren.draw_polygon(pts, fill: fill_col, stroke: stroke_col, stroke_width: @edgewidth, alpha: @alpha)
              }]
            end
          end
        end

        private

        def shade_quad(hex, t3d, x0, x1, y0, y1, z00, z10, z01, light)
          u0 = t3d.normalize(x0, y0, z00)
          u1 = t3d.normalize(x1, y0, z10)
          u2 = t3d.normalize(x0, y1, z01)
          e1 = [u1[0] - u0[0], u1[1] - u0[1], u1[2] - u0[2]]
          e2 = [u2[0] - u0[0], u2[1] - u0[1], u2[2] - u0[2]]
          nx = e1[1] * e2[2] - e1[2] * e2[1]
          ny = e1[2] * e2[0] - e1[0] * e2[2]
          nz = e1[0] * e2[1] - e1[1] * e2[0]
          len = Math.sqrt(nx * nx + ny * ny + nz * nz)
          return hex if len < 1e-12

          dot = ((nx * light[0] + ny * light[1] + nz * light[2]) / len).abs
          # Subtle shading: brighten sunlit facets slightly, deepen shadow facets gently
          if dot >= 0.65
            Color.blend(hex, "#ffffff", (dot - 0.65) * 0.25)
          else
            Color.blend(hex, "#0f172a", (0.65 - dot) * 0.35)
          end
        end
      end

      # 3D Wireframe Mesh (`ax.plot_wireframe(x, y, z)`).
      class Wireframe3DSeries < Base
        attr_reader :xs, :ys, :z, :color

        def initialize(x, y, z, color:, linewidth: 1.0, rstride: 1, cstride: 1, alpha: 0.85, label: nil, zorder: 3)
          super(zorder: zorder, alpha: alpha, label: label)
          @xs, @ys, @z = MathHelpers.normalize_grid(x, y, z)
          @color = Color.resolve(color)
          @linewidth = linewidth.to_f
          @rstride = [rstride.to_i, 1].max
          @cstride = [cstride.to_i, 1].max
        end

        def data_bounds
          vals = @z.flatten.select(&:finite?)
          { xmin: @xs.min, xmax: @xs.max, ymin: @ys.min, ymax: @ys.max, zmin: vals.min || 0.0, zmax: vals.max || 1.0 }
        end

        def legend_entries
          return [] if @label.nil? || @label.to_s.empty?

          [{ label: @label.to_s, kind: :line, color: @color, linewidth: @linewidth, linestyle: nil }]
        end

        def collect_3d_primitives(t3d, queue)
          return unless @visible

          ny = @ys.length
          nx = @xs.length
          (0...ny).step(@rstride) do |r|
            (0...(nx - 1)).each do |c|
              p0 = t3d.project(@xs[c], @ys[r], @z[r][c])
              p1 = t3d.project(@xs[c + 1], @ys[r], @z[r][c + 1])
              queue << [(p0[2] + p1[2]) * 0.5, lambda { |ren|
                ren.draw_line(p0[0], p0[1], p1[0], p1[1], stroke: @color, stroke_width: @linewidth, alpha: @alpha)
              }]
            end
          end
          (0...nx).step(@cstride) do |c|
            (0...(ny - 1)).each do |r|
              p0 = t3d.project(@xs[c], @ys[r], @z[r][c])
              p1 = t3d.project(@xs[c], @ys[r + 1], @z[r + 1][c])
              queue << [(p0[2] + p1[2]) * 0.5, lambda { |ren|
                ren.draw_line(p0[0], p0[1], p1[0], p1[1], stroke: @color, stroke_width: @linewidth, alpha: @alpha)
              }]
            end
          end
        end
      end
    end
  end
end
