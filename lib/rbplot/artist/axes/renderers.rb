# frozen_string_literal: true

require_relative "../projection_3d"
require_relative "../../color"
require_relative "../../layout/repel"
require_relative "../../mathtext"
require_relative "../../scale"
require_relative "../../ticker"

module Rbplot
  class Axes
    # Backend-agnostic rendering pipelines for Cartesian, Polar, and 3D Axes.
    module Renderers
      # Works out the panel layout (legend rows, padding, plot box) without drawing.
      # Figure#render_to uses it to align plot areas across shared axes.
      def plan_layout(cell_box, shared_ylim: nil)
        pie_mode = @series.any? { |s| (s.respond_to?(:pie?) && s.pie?) || (s.respond_to?(:full_canvas?) && s.full_canvas?) }
        cb_spec = resolved_colorbar_spec

        all_entries = collect_legend_entries
        direct_labeled_set = @direct_labels && !polar? && !three_d? && !pie_mode ? direct_label_series_labels : []
        leg_entries = direct_labeled_set.empty? ? all_entries : all_entries.reject { |e| direct_labeled_set.include?(e[:label]) }
        leg_visible = legend_visible?(leg_entries)
        leg_loc = resolved_legend_loc
        inline_rows = (leg_visible && %i[top_inline bottom].include?(leg_loc)) ? layout_inline_legend_rows(leg_entries, cell_box[:width] - 24.0) : []

        preview_ylim = (!pie_mode && !polar? && !three_d?) ? (shared_ylim || compute_limits(:y)) : nil
        layout = compute_layout(
          cell_box,
          pie_mode: pie_mode,
          has_colorbar: !cb_spec.nil?,
          has_twin_y: !@twin_axes.nil?,
          has_twin_x: !@twin_x_axes.nil?,
          legend_outside: leg_visible && leg_loc == :outside_right,
          inline_legend_rows: leg_loc == :top_inline ? inline_rows.length : 0,
          bottom_legend_rows: leg_loc == :bottom ? inline_rows.length : 0,
          direct_label_texts: direct_labeled_set,
          preview_ylim: preview_ylim
        )
        { pie_mode: pie_mode, cb_spec: cb_spec, leg_entries: leg_entries, leg_visible: leg_visible,
          leg_loc: leg_loc, inline_rows: inline_rows, preview_ylim: preview_ylim, layout: layout }
      end

      # `align` ({ top:, bottom:, left:, right: } in pixels) shrinks the plot box so
      # panels that share an axis line up exactly.
      def render(renderer, cell_box, shared_xlim: nil, shared_ylim: nil, align: nil)
        t = theme
        plan = plan_layout(cell_box, shared_ylim: shared_ylim)
        pie_mode, cb_spec, leg_entries, leg_visible, leg_loc, inline_rows, preview_ylim, layout =
          plan.values_at(:pie_mode, :cb_spec, :leg_entries, :leg_visible, :leg_loc, :inline_rows, :preview_ylim, :layout)
        plot_box = align ? align_plot_box(layout[:plot_box], align) : layout[:plot_box]
        layout = layout.merge(plot_box: plot_box)

        draw_header(renderer, cell_box, plot_box, layout, leg_visible && leg_loc == :top_inline ? inline_rows : nil)

        if polar?
          render_polar(renderer, plot_box, cb_spec, leg_entries, leg_visible, leg_loc)
          draw_caption(renderer, cell_box, plot_box)
          return
        end

        if three_d?
          render_3d(renderer, plot_box, cb_spec, leg_entries, leg_visible, leg_loc)
          draw_caption(renderer, cell_box, plot_box)
          return
        end

        eff_xlim = shared_xlim || compute_limits(:x)
        eff_ylim = preview_ylim || compute_limits(:y)
        eff_xlim = [eff_xlim[1], eff_xlim[0]] if @invert_x
        eff_ylim = [eff_ylim[1], eff_ylim[0]] if @invert_y

        if @aspect && @aspect != :auto && !pie_mode && @xscale.is_a?(Scale::Linear) && @yscale.is_a?(Scale::Linear)
          plot_box = apply_aspect_ratio(plot_box, eff_xlim, eff_ylim, @aspect)
        end

        unless pie_mode || inset?
          renderer.register_plot_area(
            box: plot_box, xlim: eff_xlim, ylim: eff_ylim,
            xscale: scale_name(@xscale), yscale: scale_name(@yscale), polar: false
          )
        end

        unless pie_mode
          bg = @facecolor ? Color.resolve(@facecolor) : t.axes_facecolor
          renderer.with_group(inset? ? "rp-inset-bg" : "rp-axes-bg") do
            renderer.draw_rect(plot_box[:x], plot_box[:y], plot_box[:width], plot_box[:height], fill: bg, stroke: nil)
          end
        end

        x_label_map = (@custom_xticks && @custom_xticklabels) ? @custom_xticks.zip(@custom_xticklabels).to_h : nil
        transform = Transform.new(
          plot_box: plot_box, xlim: eff_xlim, ylim: eff_ylim,
          xscale: @xscale, yscale: @yscale, theme: t,
          xformatter: @xformatter, yformatter: @yformatter,
          x_label_map: x_label_map, time_zone: @time_zone
        )

        x_ticks = pie_mode ? [] : compute_ticks(:x, eff_xlim)
        y_ticks = pie_mode ? [] : compute_ticks(:y, eff_ylim)
        x_minor = (!pie_mode && (@minor_ticks || minor_grid_enabled?)) ? compute_minor_ticks(:x, x_ticks, eff_xlim) : []
        y_minor = (!pie_mode && (@minor_ticks || minor_grid_enabled?)) ? compute_minor_ticks(:y, y_ticks, eff_ylim) : []
        renderer.with_group("rp-grid") { draw_grid(renderer, transform, x_ticks, y_ticks, x_minor, y_minor) } unless pie_mode

        renderer.with_clip(plot_box[:x], plot_box[:y], plot_box[:width], plot_box[:height]) do
          @series.each_with_index.sort_by { |s, i| [s.zorder, i] }.each do |artist, idx|
            sid = series_dom_id(artist, idx)
            renderer.with_series(id: sid, label: artist.label, color: artist.respond_to?(:color) ? artist.color : nil) do
              artist.draw(renderer, transform)
            end
            register_series_interactive_points(renderer, sid, artist, transform)
          end
        end

        render_twin_axes(renderer, plot_box, eff_xlim, eff_ylim, x_label_map)

        unless pie_mode
          draw_spines_and_ticks(renderer, transform, x_ticks, y_ticks, x_minor, y_minor)
          draw_axis_labels(renderer, plot_box, layout[:left_pad])
        end

        draw_direct_labels(renderer, transform, plot_box) if @direct_labels && !pie_mode
        draw_scatter_point_labels(renderer, transform, plot_box) unless pie_mode
        draw_inset_zoom_indicators(renderer, transform) unless @inset_zoom_indicators.empty?
        draw_annotations(renderer, transform, plot_box) unless @annotations.empty?
        draw_colorbar(renderer, plot_box, cb_spec) if cb_spec
        draw_legend(renderer, plot_box, leg_entries, loc: leg_loc) if leg_visible && !%i[top_inline bottom].include?(leg_loc)
        draw_bottom_legend(renderer, plot_box, layout, inline_rows) if leg_visible && leg_loc == :bottom
        render_insets(renderer, plot_box)
        draw_caption(renderer, cell_box, plot_box)
      end

      private

      def render_twin_axes(renderer, plot_box, eff_xlim, eff_ylim, x_label_map)
        t = theme
        if @twin_axes
          twin_ylim = @twin_axes.compute_limits(:y)
          twin_ylim = [twin_ylim[1], twin_ylim[0]] if @twin_axes.yaxis_inverted?
          twin_transform = Transform.new(
            plot_box: plot_box, xlim: eff_xlim, ylim: twin_ylim,
            xscale: @xscale, yscale: @twin_axes.yscale, theme: t,
            xformatter: @xformatter, yformatter: @twin_axes.yformatter,
            x_label_map: x_label_map
          )
          renderer.with_clip(plot_box[:x], plot_box[:y], plot_box[:width], plot_box[:height]) do
            @twin_axes.series.each_with_index.sort_by { |a, i| [a.zorder, i] }.each do |a, idx|
              renderer.with_series(id: "twin-y-#{idx}", label: a.label) { a.draw(renderer, twin_transform) }
            end
          end
          draw_twin_y_axis(renderer, twin_transform, @twin_axes.compute_ticks(:y, twin_ylim))
        end

        return unless @twin_x_axes

        twin_xlim = @twin_x_axes.compute_limits(:x)
        twin_xlim = [twin_xlim[1], twin_xlim[0]] if @twin_x_axes.xaxis_inverted?
        twin_x_transform = Transform.new(
          plot_box: plot_box, xlim: twin_xlim, ylim: eff_ylim,
          xscale: @twin_x_axes.xscale, yscale: @yscale, theme: t,
          xformatter: @twin_x_axes.xformatter, yformatter: @yformatter
        )
        renderer.with_clip(plot_box[:x], plot_box[:y], plot_box[:width], plot_box[:height]) do
          @twin_x_axes.series.each_with_index.sort_by { |a, i| [a.zorder, i] }.each do |a, idx|
            renderer.with_series(id: "twin-x-#{idx}", label: a.label) { a.draw(renderer, twin_x_transform) }
          end
        end
        draw_twin_x_axis(renderer, twin_x_transform, @twin_x_axes.compute_ticks(:x, twin_xlim))
      end

      def render_insets(renderer, plot_box)
        t = theme
        @insets.each do |child|
          ib = child.inset_bounds
          inset_cell = {
            x: plot_box[:x] + ib[0] * plot_box[:width],
            y: plot_box[:y] + plot_box[:height] - (ib[1] + ib[3]) * plot_box[:height],
            width: ib[2] * plot_box[:width],
            height: ib[3] * plot_box[:height]
          }
          renderer.draw_rect(
            inset_cell[:x], inset_cell[:y], inset_cell[:width], inset_cell[:height],
            fill: t.figure_facecolor, stroke: t.spine_color, stroke_width: 0.9, alpha: 0.96, rx: 3.0
          )
          child.render(renderer, inset_cell)
        end
      end

      def align_plot_box(box, align)
        top = box[:y]
        bottom = box[:y] + box[:height]
        left = box[:x]
        right = box[:x] + box[:width]
        top = align[:top] if align[:top] && align[:top] > top
        bottom = align[:bottom] if align[:bottom] && align[:bottom] < bottom
        left = align[:left] if align[:left] && align[:left] > left
        right = align[:right] if align[:right] && align[:right] < right
        return box if bottom - top < 10 || right - left < 10

        box.merge(x: left, y: top, width: right - left, height: bottom - top)
      end

      def render_polar(renderer, plot_box, cb_spec, leg_entries, leg_visible, leg_loc)
        t = theme
        rlim = compute_limits(:y)
        theta_map = (@polar_theta_deg && @polar_theta_labels) ? @polar_theta_deg.map(&:round).zip(@polar_theta_labels).to_h : nil
        pt = PolarTransform.new(
          plot_box: plot_box, rlim: rlim,
          theta_offset: @theta_offset, theta_direction: @theta_direction,
          theme: t, rformatter: @yformatter, theta_label_map: theta_map
        )

        bg = @facecolor ? Color.resolve(@facecolor) : t.axes_facecolor
        renderer.draw_circle(pt.cx, pt.cy, pt.max_r_px, fill: bg, stroke: nil)

        r_ticks = @custom_yticks || Ticker.linear_ticks(rlim[0], rlim[1], target_count: 5).reject { |v| v <= rlim[0] + 1e-9 }
        r_ticks.each do |rv|
          rp = pt.radius_to_px(rv)
          next if rp <= 1.0 || rp > pt.max_r_px + 1.0

          renderer.draw_circle(pt.cx, pt.cy, rp, fill: nil, stroke: t.grid_color, stroke_width: t.grid_width, alpha: t.grid_alpha)
        end

        angles_deg = @polar_theta_deg || [0, 45, 90, 135, 180, 225, 270, 315]
        angles_deg.each_with_index do |deg, i|
          theta = deg * Math::PI / 180.0
          ox, oy = pt.data_to_px(theta, rlim[1])
          renderer.draw_line(pt.cx, pt.cy, ox, oy, stroke: t.grid_color, stroke_width: t.grid_width, alpha: t.grid_alpha)

          rad = pt.theta_to_screen_rad(theta)
          lr = pt.max_r_px + 14.0
          lx = pt.cx + Math.cos(rad) * lr
          ly = pt.cy - Math.sin(rad) * lr
          lbl = (@polar_theta_labels && @polar_theta_labels[i]) || "#{deg.round}\u00b0"
          anchor = Math.cos(rad) > 0.25 ? :start : (Math.cos(rad) < -0.25 ? :end : :middle)
          renderer.draw_text(lx, ly, lbl, color: t.axis_color, size: t.tick_size,
                             anchor: anchor, baseline: :central, family: active_font_family, tabular_nums: true)
        end

        renderer.draw_circle(pt.cx, pt.cy, pt.max_r_px, fill: nil, stroke: t.spine_color, stroke_width: t.spine_width)

        @series.each_with_index.sort_by { |s, i| [s.zorder, i] }.each do |artist, idx|
          renderer.with_series(id: series_dom_id(artist, idx), label: artist.label) do
            artist.draw(renderer, pt)
          end
        end

        label_rad = pt.theta_to_screen_rad(22.5 * Math::PI / 180.0)
        r_ticks.each do |rv|
          rp = pt.radius_to_px(rv)
          next if rp < 8.0 || rp > pt.max_r_px + 1.0

          lx = pt.cx + Math.cos(label_rad) * rp + 3.0
          ly = pt.cy - Math.sin(label_rad) * rp
          renderer.draw_text(lx, ly, pt.format_y(rv), color: t.axis_color, size: t.tick_size * 0.88,
                             anchor: :start, baseline: :central, family: active_font_family, tabular_nums: true)
        end

        @annotations.each { |ann| ann.draw(renderer, pt) }
        draw_colorbar(renderer, plot_box, cb_spec) if cb_spec
        draw_legend(renderer, plot_box, leg_entries, loc: leg_loc) if leg_visible && leg_loc != :top_inline
      end

      def render_3d(renderer, plot_box, cb_spec, leg_entries, leg_visible, leg_loc)
        t = theme
        xlim = compute_limits(:x)
        ylim = compute_limits(:y)
        zlim = compute_limits(:z)

        t3d = Artist::Projection3D::Transform3D.new(
          plot_box: plot_box, xlim: xlim, ylim: ylim, zlim: zlim,
          elev: @elev, azim: @azim, theme: t,
          xformatter: @xformatter, yformatter: @yformatter, zformatter: @zformatter
        )

        Artist::Projection3D::BoxRenderer.draw_cube(
          renderer, t3d,
          xlabel: display_xlabel, ylabel: display_ylabel, zlabel: @zlabel,
          font_family: active_font_family
        )

        # Painter's algorithm: collect all 3D facets/segments/markers across series and sort back-to-front
        queue = []
        @series.each do |artist|
          artist.collect_3d_primitives(t3d, queue) if artist.respond_to?(:collect_3d_primitives)
        end
        queue.sort_by(&:first).each { |_, draw_fn| draw_fn.call(renderer) }

        draw_colorbar(renderer, plot_box, cb_spec) if cb_spec
        draw_legend(renderer, plot_box, leg_entries, loc: leg_loc) if leg_visible && leg_loc != :top_inline
      end

      def draw_header(renderer, cell_box, plot_box, layout, inline_rows)
        t = theme
        left_align = (t.title_align == :left)
        hx = left_align ? (cell_box[:x] + (inset? ? 8.0 : 12.0)) : (plot_box[:x] + plot_box[:width] / 2.0)
        anchor = left_align ? :start : :middle

        if layout[:title_y]
          tsize = inset? ? [t.title_size * 0.78, 11.0].max : t.title_size
          (layout[:title_lines] || [t.title_text(@title)]).each_with_index do |line, i|
            renderer.draw_text(
              hx, layout[:title_y] + i * tsize * 1.18, line,
              color: t.title_color, size: tsize, weight: t.title_weight || 700,
              anchor: anchor, family: active_font_family, letter_spacing: t.title_tracking,
              rotate: inset? ? 0.0 : t.title_rotate.to_f
            )
          end
        end

        if layout[:subtitle_y]
          (layout[:subtitle_lines] || [@subtitle]).each_with_index do |line, i|
            renderer.draw_text(
              hx, layout[:subtitle_y] + i * t.subtitle_size * 1.25, line,
              color: t.subtitle_color, size: t.subtitle_size, weight: 400,
              anchor: anchor, family: active_font_family
            )
          end
        end

        return unless inline_rows && !inline_rows.empty? && layout[:inline_legend_y]

        draw_top_inline_legend(renderer, hx, layout[:inline_legend_y], inline_rows, centered: !left_align)
      end

      # Legend centred in a row (or rows) under the plot: legend(loc: :bottom).
      def draw_bottom_legend(renderer, plot_box, layout, rows)
        return if rows.empty? || layout[:bottom_legend_y].nil?

        draw_top_inline_legend(renderer, plot_box[:x] + plot_box[:width] / 2.0, layout[:bottom_legend_y], rows, centered: true)
      end

      def draw_caption(renderer, cell_box, plot_box)
        return unless @caption && !@caption.empty?

        t = theme
        cx = t.title_align == :left ? (cell_box[:x] + 12.0) : plot_box[:x]
        cy = cell_box[:y] + cell_box[:height] - 5.0
        renderer.draw_text(cx, cy, @caption, color: t.caption_color, size: t.caption_size,
                           weight: 400, anchor: :start, family: active_font_family)
      end

      def draw_grid(renderer, transform, x_ticks, y_ticks, x_minor, y_minor)
        t = theme
        box = transform.plot_box
        vis = @grid_override ? @grid_override[:visible] : t.grid_visible
        axis = (@grid_override && @grid_override[:axis]) || t.grid_axis

        if minor_grid_enabled?
          m_axis = (@minor_grid_override && @minor_grid_override[:axis]) || axis
          m_col = (@minor_grid_override && @minor_grid_override[:color]) || t.minor_grid_color
          m_dash = (@minor_grid_override && !@minor_grid_override[:dasharray].nil?) ? @minor_grid_override[:dasharray] : nil
          m_alpha = (@minor_grid_override && @minor_grid_override[:alpha]) || t.minor_grid_alpha

          if m_axis == :both || m_axis == :y
            y_minor.each do |yv|
              next unless transform.yscale.valid_value?(yv)

              _, py = transform.data_to_px(transform.xlim[0], yv)
              next if py < box[:y] - 0.5 || py > box[:y] + box[:height] + 0.5

              renderer.draw_line(box[:x], py, box[:x] + box[:width], py,
                                 stroke: m_col, stroke_width: t.grid_width * 0.75, dasharray: m_dash, alpha: m_alpha)
            end
          end

          if m_axis == :both || m_axis == :x
            x_minor.each do |xv|
              next unless transform.xscale.valid_value?(xv)

              px, _ = transform.data_to_px(xv, transform.ylim[0])
              next if px < box[:x] - 0.5 || px > box[:x] + box[:width] + 0.5

              renderer.draw_line(px, box[:y], px, box[:y] + box[:height],
                                 stroke: m_col, stroke_width: t.grid_width * 0.75, dasharray: m_dash, alpha: m_alpha)
            end
          end
        end

        return unless vis

        color = (@grid_override && @grid_override[:color]) || t.grid_color
        dash = (@grid_override && !@grid_override[:dasharray].nil?) ? @grid_override[:dasharray] : t.grid_dasharray
        alpha = (@grid_override && @grid_override[:alpha]) || t.grid_alpha

        if axis == :both || axis == :y
          y_ticks.each do |yv|
            next unless transform.yscale.valid_value?(yv)

            _, py = transform.data_to_px(transform.xlim[0], yv)
            next if py < box[:y] - 0.5 || py > box[:y] + box[:height] + 0.5

            renderer.draw_line(box[:x], py, box[:x] + box[:width], py,
                               stroke: color, stroke_width: t.grid_width, dasharray: dash, alpha: alpha)
          end
        end

        if axis == :both || axis == :x
          x_ticks.each do |xv|
            next unless transform.xscale.valid_value?(xv)

            px, _ = transform.data_to_px(xv, transform.ylim[0])
            next if px < box[:x] - 0.5 || px > box[:x] + box[:width] + 0.5

            renderer.draw_line(px, box[:y], px, box[:y] + box[:height],
                               stroke: color, stroke_width: t.grid_width, dasharray: dash, alpha: alpha)
          end
        end

        y_lo, y_hi = transform.ylim.minmax
        # A category axis (horizontal bars, labelled positions) has no meaningful zero.
        if transform.yscale.is_a?(Scale::Linear) && y_lo < 0.0 && y_hi > 0.0 && !@custom_yticklabels
          _, zy = transform.data_to_px(transform.xlim[0], 0.0)
          if zy > box[:y] + 2.0 && zy < box[:y] + box[:height] - 2.0
            renderer.draw_line(box[:x], zy, box[:x] + box[:width], zy,
                               stroke: t.zero_line_color, stroke_width: t.zero_line_width, alpha: 0.9)
          end
        end

        x_lo, x_hi = transform.xlim.minmax
        if (axis == :both || axis == :x) && transform.xscale.is_a?(Scale::Linear) && x_lo < 0.0 && x_hi > 0.0 && !@custom_xticklabels
          zx, _ = transform.data_to_px(0.0, transform.ylim[0])
          if zx > box[:x] + 2.0 && zx < box[:x] + box[:width] - 2.0
            renderer.draw_line(zx, box[:y], zx, box[:y] + box[:height],
                               stroke: t.zero_line_color, stroke_width: t.zero_line_width, alpha: 0.75)
          end
        end
      end

      def draw_spines_and_ticks(renderer, transform, x_ticks, y_ticks, x_minor, y_minor)
        t = theme
        box = transform.plot_box
        x0 = box[:x]
        x1 = box[:x] + box[:width]
        y0 = box[:y]
        y1 = box[:y] + box[:height]
        tick_sz = inset? ? [t.tick_size * 0.82, 8.5].max : t.tick_size

        {
          bottom: [x0, y1, x1, y1],
          left: [x0, y0, x0, y1],
          top: [x0, y0, x1, y0],
          right: [x1, y0, x1, y1]
        }.each do |side, (ax, ay, bx, by)|
          sp = @spines[side]
          vis = sp[:visible].nil? ? t.spines_visible[side] : sp[:visible]
          next unless vis

          renderer.draw_line(ax, ay, bx, by,
                             stroke: sp[:color] || t.spine_color,
                             stroke_width: sp[:width] || t.spine_width)
        end

        if @minor_ticks
          x_minor.each do |xv|
            next unless transform.xscale.valid_value?(xv)

            px, _ = transform.data_to_px(xv, transform.ylim[0])
            next if px < x0 - 0.5 || px > x1 + 0.5

            renderer.draw_line(px, y1, px, y1 + t.minor_tick_length, stroke: t.spine_color, stroke_width: 0.7)
          end

          left_vis = @spines[:left][:visible].nil? ? t.spines_visible[:left] : @spines[:left][:visible]
          if left_vis
            y_minor.each do |yv|
              next unless transform.yscale.valid_value?(yv)

              _, py = transform.data_to_px(transform.xlim[0], yv)
              next if py < y0 - 0.5 || py > y1 + 0.5

              renderer.draw_line(x0 - t.minor_tick_length, py, x0, py, stroke: t.spine_color, stroke_width: 0.7)
            end
          end
        end

        renderer.with_group("rp-xaxis") do
          x_stride = compute_xtick_label_stride(x_ticks, transform, box[:width])
          date_labels = transform.xscale.is_a?(Scale::DateTime) ? Ticker.datetime_labels(x_ticks, tz: @time_zone, fiscal_start: fiscal_start_month, fiscal_label: @fiscal_year_label) : nil
          x_ticks.each_with_index do |xv, i|
            next unless transform.xscale.valid_value?(xv)

            px, _ = transform.data_to_px(xv, transform.ylim[0])
            next if px < x0 - 1.0 || px > x1 + 1.0

            renderer.draw_line(px, y1, px, y1 + t.tick_length, stroke: t.spine_color, stroke_width: 0.9)
            next if @hide_xticklabels || (x_stride > 1 && (i % x_stride) != 0)

            lbl = (@custom_xticklabels && @custom_xticklabels[i]) || date_labels&.at(i) || transform.format_x(xv)
            if @xtick_rotation.abs > 1.0
              renderer.draw_text(px, y1 + t.tick_length + 11.0, lbl, color: t.axis_color, size: tick_sz,
                                 anchor: :end, rotate: -@xtick_rotation, family: active_font_family, tabular_nums: true)
            else
              renderer.draw_text(px, y1 + t.tick_length + (inset? ? 10.0 : 12.5), lbl, color: t.axis_color, size: tick_sz,
                                 anchor: :middle, family: active_font_family, tabular_nums: true)
            end
          end
        end

        left_vis = @spines[:left][:visible].nil? ? t.spines_visible[:left] : @spines[:left][:visible]
        renderer.with_group("rp-yaxis") do
          y_stride = compute_ytick_label_stride(y_ticks, box[:height])
          y_ticks.each_with_index do |yv, i|
            next unless transform.yscale.valid_value?(yv)

            _, py = transform.data_to_px(transform.xlim[0], yv)
            next if py < y0 - 1.0 || py > y1 + 1.0

            if left_vis
              renderer.draw_line(x0 - t.tick_length, py, x0, py, stroke: t.spine_color, stroke_width: 0.9)
            end
            next if @hide_yticklabels || (y_stride > 1 && (i % y_stride) != 0)

            lbl = (@custom_yticklabels && @custom_yticklabels[i]) || transform.format_y(yv)
            renderer.draw_text(x0 - t.tick_length - 4.0, py, lbl, color: t.axis_color, size: tick_sz,
                               anchor: :end, baseline: :central, family: active_font_family, tabular_nums: true)
          end
        end
      end

      def draw_twin_y_axis(renderer, twin_transform, y_ticks)
        t = theme
        box = twin_transform.plot_box
        x1 = box[:x] + box[:width]
        y0 = box[:y]
        y1 = box[:y] + box[:height]

        renderer.draw_line(x1, y0, x1, y1, stroke: t.spine_color, stroke_width: t.spine_width)
        y_ticks.each do |yv|
          next unless twin_transform.yscale.valid_value?(yv)

          _, py = twin_transform.data_to_px(twin_transform.xlim[0], yv)
          next if py < y0 - 1.0 || py > y1 + 1.0

          renderer.draw_line(x1, py, x1 + t.tick_length, py, stroke: t.spine_color, stroke_width: 0.9)
          lbl = twin_transform.format_y(yv)
          renderer.draw_text(x1 + t.tick_length + 4.0, py, lbl, color: t.axis_color, size: t.tick_size,
                             anchor: :start, baseline: :central, family: active_font_family, tabular_nums: true)
        end

        return unless @twin_axes.ylabel && !@twin_axes.ylabel.empty?

        renderer.draw_text(x1 + 48.0, y0 + box[:height] / 2.0, @twin_axes.ylabel, color: t.text_color,
                           size: t.label_size, weight: 500, anchor: :middle, rotate: 90, family: active_font_family)
      end

      def draw_twin_x_axis(renderer, twin_x_transform, x_ticks)
        t = theme
        box = twin_x_transform.plot_box
        x0 = box[:x]
        x1 = box[:x] + box[:width]
        y0 = box[:y]

        renderer.draw_line(x0, y0, x1, y0, stroke: t.spine_color, stroke_width: t.spine_width)
        x_ticks.each do |xv|
          next unless twin_x_transform.xscale.valid_value?(xv)

          px, _ = twin_x_transform.data_to_px(xv, twin_x_transform.ylim[0])
          next if px < x0 - 1.0 || px > x1 + 1.0

          renderer.draw_line(px, y0 - t.tick_length, px, y0, stroke: t.spine_color, stroke_width: 0.9)
          lbl = twin_x_transform.format_x(xv)
          renderer.draw_text(px, y0 - t.tick_length - 4.0, lbl, color: t.axis_color, size: t.tick_size,
                             anchor: :middle, family: active_font_family, tabular_nums: true)
        end

        return unless @twin_x_axes.xlabel && !@twin_x_axes.xlabel.empty?

        renderer.draw_text(x0 + box[:width] / 2.0, y0 - t.tick_length - 18.0, @twin_x_axes.xlabel,
                           color: t.text_color, size: t.label_size, weight: 500, anchor: :middle, family: active_font_family)
      end

      def draw_axis_labels(renderer, box, left_pad = nil)
        t = theme
        if !@hide_xticklabels && display_xlabel && !display_xlabel.empty?
          lx = box[:x] + box[:width] / 2.0
          ly = box[:y] + box[:height] + (@xtick_rotation.abs > 10.0 ? 52.0 : 36.0)
          renderer.draw_text(lx, ly, display_xlabel, color: t.text_color, size: t.label_size,
                             weight: 500, anchor: :middle, family: active_font_family)
        end

        return unless !@hide_yticklabels && display_ylabel && !display_ylabel.empty?

        offset = left_pad ? [left_pad - 14.0, 42.0].max : 48.0
        lx = box[:x] - offset
        ly = box[:y] + box[:height] / 2.0
        renderer.draw_text(lx, ly, display_ylabel, color: t.text_color, size: t.label_size,
                           weight: 500, anchor: :middle, rotate: -90, family: active_font_family)
      end

      def draw_inset_zoom_indicators(renderer, transform)
        t = theme
        @inset_zoom_indicators.each do |ind|
          inset = ind[:inset]
          ixlim = inset.xlim || inset.compute_limits(:x)
          iylim = inset.ylim || inset.compute_limits(:y)
          px0, py0 = transform.data_to_px(ixlim[0], iylim[0])
          px1, py1 = transform.data_to_px(ixlim[1], iylim[1])
          col = ind[:edgecolor] ? Color.resolve(ind[:edgecolor]) : t.spine_color
          renderer.draw_rect(
            [px0, px1].min, [py0, py1].min, (px1 - px0).abs, (py1 - py0).abs,
            fill: nil, stroke: col, stroke_width: 1.0, alpha: ind[:alpha]
          )
        end
      end

      def draw_colorbar(renderer, box, spec)
        t = theme
        cb_x = box[:x] + box[:width] + 12.0
        cb_y = box[:y]
        cb_w = 13.0
        cb_h = box[:height]

        stops = (0..12).map { |i| [i / 12.0, Color.colormap(spec[:cmap], 1.0 - i / 12.0)] }
        renderer.draw_gradient_rect(cb_x, cb_y, cb_w, cb_h, stops: stops, stroke: t.spine_color, stroke_width: 0.7)

        ticks = Ticker.linear_ticks(spec[:vmin], spec[:vmax], target_count: 5)
        span = (spec[:vmax] - spec[:vmin]).abs < 1e-12 ? 1.0 : (spec[:vmax] - spec[:vmin])
        ticks.each do |val|
          frac = (val - spec[:vmin]) / span
          py = cb_y + cb_h - frac * cb_h
          next if py < cb_y - 1.0 || py > cb_y + cb_h + 1.0

          renderer.draw_line(cb_x + cb_w, py, cb_x + cb_w + 3.0, py, stroke: t.spine_color, stroke_width: 0.8)
          renderer.draw_text(cb_x + cb_w + 6.0, py, Ticker.format_number(val), color: t.axis_color,
                             size: t.tick_size * 0.92, anchor: :start, baseline: :central,
                             family: active_font_family, tabular_nums: true)
        end

        return unless spec[:label] && !spec[:label].to_s.empty?

        renderer.draw_text(cb_x + cb_w + 38.0, cb_y + cb_h / 2.0, spec[:label].to_s,
                           color: t.text_color, size: t.label_size * 0.92, anchor: :middle,
                           rotate: 90, family: active_font_family)
      end

      def draw_top_inline_legend(renderer, start_x, start_y, rows, centered: false)
        t = theme
        swatch_w = 16.0
        gap = 6.0
        item_gap = 16.0
        row_h = 17.0

        rows.each_with_index do |row, r_idx|
          cy = start_y + r_idx * row_h
          row_total_w = row.sum { |e| e[:width] } + item_gap * [row.length - 1, 0].max
          cx = centered ? (start_x - row_total_w / 2.0) : start_x

          row.each do |entry|
            renderer.with_legend_item(series_id: entry[:series_id], label: entry[:label]) do
              draw_legend_swatch(renderer, cx, cy, swatch_w, entry)
              renderer.draw_text(
                cx + swatch_w + gap, cy, entry[:label],
                color: t.text_color, size: t.legend_size, weight: 500,
                anchor: :start, baseline: :central, family: active_font_family
              )
            end
            cx += entry[:width] + item_gap
          end
        end
      end

      def draw_legend(renderer, box, entries, loc:)
        t = theme
        cfg = @legend_config || { frame: nil, title: nil }
        show_frame = cfg[:frame].nil? ? (t.legend_style == :box) : cfg[:frame]
        row_h = 18.0
        pad_x = 10.0
        pad_y = 8.0
        swatch_w = 18.0
        gap = 7.0
        title_extra = (cfg[:title] && !cfg[:title].to_s.empty?) ? 18.0 : 0.0
        text_w = TextMetrics.max_width(entries.map { |e| e[:label] }, size: t.legend_size)
        text_w = [text_w, TextMetrics.width(cfg[:title].to_s, size: t.legend_size, bold: true) - swatch_w - gap].max if title_extra > 0

        leg_w = pad_x * 2 + swatch_w + gap + text_w + 2.0
        leg_h = pad_y * 2 + title_extra + entries.length * row_h

        margin = 10.0
        lx, ly = case loc
                 when :upper_left then [box[:x] + margin, box[:y] + margin]
                 when :lower_left then [box[:x] + margin, box[:y] + box[:height] - leg_h - margin]
                 when :lower_right then [box[:x] + box[:width] - leg_w - margin, box[:y] + box[:height] - leg_h - margin]
                 when :outside_right then [box[:x] + box[:width] + 14.0, box[:y]]
                 else [box[:x] + box[:width] - leg_w - margin, box[:y] + margin]
                 end

        if show_frame
          renderer.draw_rect(lx, ly, leg_w, leg_h,
                             fill: t.legend_facecolor, stroke: t.legend_edgecolor,
                             stroke_width: 0.9, alpha: t.legend_alpha, rx: 4.0)
        end

        curr_y = ly + pad_y
        if title_extra > 0
          renderer.draw_text(lx + pad_x, curr_y + 9.0, cfg[:title].to_s, color: t.title_color,
                             size: t.legend_size, weight: 600, anchor: :start, baseline: :central,
                             family: active_font_family)
          curr_y += title_extra
        end

        entries.each do |entry|
          cy = curr_y + row_h / 2.0
          sx = lx + pad_x
          renderer.with_legend_item(series_id: entry[:series_id], label: entry[:label]) do
            draw_legend_swatch(renderer, sx, cy, swatch_w, entry)
            renderer.draw_text(sx + swatch_w + gap, cy, entry[:label], color: t.text_color,
                               size: t.legend_size, anchor: :start, baseline: :central,
                               family: active_font_family)
          end
          curr_y += row_h
        end
      end

      def draw_legend_swatch(renderer, sx, cy, swatch_w, entry)
        case entry[:kind]
        when :line
          renderer.draw_line(sx, cy, sx + swatch_w, cy,
                             stroke: entry[:color], stroke_width: [entry[:linewidth].to_f, 2.2].max,
                             dasharray: entry[:linestyle] == :none ? nil : entry[:linestyle])
          if entry[:marker]
            renderer.draw_marker(sx + swatch_w / 2.0, cy, shape: entry[:marker], size: 3.5,
                                 color: entry[:markercolor] || entry[:color])
          end
        when :marker
          renderer.draw_marker(sx + swatch_w / 2.0, cy, shape: entry[:marker] || :solid_circle,
                               size: 4.2, color: entry[:color])
        else
          renderer.draw_rect(sx + 2.0, cy - 4.5, swatch_w - 4.0, 9.0,
                             fill: entry[:color], stroke: entry[:edgecolor], stroke_width: 0.6, rx: 2.0)
        end
      end

      def register_series_interactive_points(renderer, sid, artist, transform)
        return unless renderer.respond_to?(:register_interactive_points)
        return unless renderer.is_a?(Backends::HtmlBackend) || renderer.is_a?(Backends::SvgBackend)

        if artist.respond_to?(:interactive_points)
          pts = artist.interactive_points(transform)
          renderer.register_interactive_points(series_id: sid, label: artist.label || @title || "Region", color: nil, points: pts)
          return
        end

        xs, ys, col = case artist
                      when Artist::Line2D
                        [artist.x, artist.y, artist.color]
                      when Artist::AreaSeries
                        [artist.x, artist.y1, artist.color]
                      when Artist::ScatterSeries
                        [artist.x, artist.y, artist.color]
                      when Artist::BarSeries
                        bar_col = artist.color.is_a?(Array) ? artist.color.first : (artist.color || theme.color_at(0))
                        artist.orientation == :horizontal ? [artist.values, artist.positions, bar_col] : [artist.positions, artist.values, bar_col]
                      else
                        return
                      end

        return if xs.nil? || ys.nil? || xs.empty?

        lbl = (artist.label && !artist.label.to_s.empty?) ? artist.label.to_s : (@ylabel || @title || sid)
        tip = artist.tooltip_template
        link = artist.href
        x_labels = artist.is_a?(Artist::BarSeries) ? @custom_xticklabels : nil

        # Keep the embedded payload compact: <= 160 points per series, or 2,000 when
        # points carry their own tooltips or links.
        n = [xs.length, ys.length].min
        cap = tip || link ? 2000 : 160
        stride = n > cap ? (n / cap.to_f).ceil : 1
        pts = []
        i = 0
        while i < n
          xv = xs[i]
          yv = ys[i]
          if transform.valid_point?(xv, yv)
            px, py = transform.data_to_px(xv, yv)
            fx = x_labels && x_labels[i] ? x_labels[i] : transform.format_x(xv)
            fy = transform.format_y(yv)
            pt = [px.round(1), py.round(1), fx, fy]
            if tip || link
              raw_x = x_labels && x_labels[i] ? x_labels[i] : xv
              pt << (tip ? interaction_text(tip, raw_x, yv, fx, fy, lbl) : nil)
              pt << (link ? interaction_text(link, raw_x, yv, fx, fy, lbl) : nil)
            end
            pts << pt
          end
          i += stride
        end

        renderer.register_interactive_points(series_id: sid, label: lbl, color: col, points: pts)
      end

      def interaction_text(template, raw_x, raw_y, fx, fy, label)
        if template.respond_to?(:call)
          template.call(raw_x, raw_y, label).to_s
        elsif !template.to_s.include?("%")
          template.to_s
        else
          format(template.to_s, x: fx, y: fy, label: label)
        end
      rescue KeyError, ArgumentError => e
        raise InvalidStyleError, "Bad tooltip/href template #{template.inspect}: #{e.message}. Use %{x}, %{y}, %{label}."
      end

      def draw_scatter_point_labels(renderer, transform, plot_box)
        scatters = @series.select { |s| s.is_a?(Artist::ScatterSeries) && s.visible && s.point_labels && !s.point_labels.empty? }
        return if scatters.empty?

        t = theme
        obstacles = []
        @series.each do |s|
          next unless s.is_a?(Artist::ScatterSeries) && s.visible

          s.x.each_with_index do |xv, i|
            yv = s.y[i]
            next unless transform.valid_point?(xv, yv)

            px, py = transform.data_to_px(xv, yv)
            obstacles << { x: px, y: py, r: s.sizes[i] || s.sizes.first || 4.5 }
          end
        end

        repel_items = []
        static_items = []

        scatters.each do |s|
          size = s.label_size || 9.5
          s.x.each_with_index do |xv, i|
            lbl = s.point_labels[i]
            next if lbl.nil? || lbl.empty?

            yv = s.y[i]
            next unless transform.valid_point?(xv, yv)

            px, py = transform.data_to_px(xv, yv)
            r = s.sizes[i] || s.sizes.first || 4.5
            item = {
              label: lbl,
              ax: px,
              ay: py,
              r: r,
              size: size,
              w: [lbl.length * size * 0.57 + 6.0, 18.0].max,
              h: size + 4.0,
              color: s.point_color_at(i)
            }
            if s.repel
              repel_items << item
            else
              static_items << item
            end
          end
        end

        halo_bg = (t.axes_facecolor && t.axes_facecolor != "none") ? t.axes_facecolor : t.figure_facecolor

        unless repel_items.empty?
          placed = Layout::Repel.solve(repel_items, bounds: plot_box, obstacles: obstacles, iterations: 95, padding: 4.5)
          placed.each_with_index do |p, idx|
            sz = repel_items[idx][:size]
            if p[:leader_from] && p[:leader_to]
              renderer.draw_line(
                p[:leader_from][0], p[:leader_from][1],
                p[:leader_to][0], p[:leader_to][1],
                stroke: t.subtitle_color, stroke_width: 0.9, alpha: 0.68
              )
            end
            renderer.draw_rect(
              p[:x0] + 0.5, p[:y0] + 0.5, p[:w] - 1.0, p[:h] - 1.0,
              fill: halo_bg, stroke: nil, alpha: 0.84, rx: 2.5
            )
            renderer.draw_text(
              p[:lx], p[:ly], p[:label],
              color: t.text_color, size: sz, weight: 500,
              anchor: :middle, baseline: :central, family: active_font_family
            )
          end
        end

        static_items.each do |it|
          renderer.draw_text(
            it[:ax], it[:ay] - it[:r] - 5.0, it[:label],
            color: t.text_color, size: it[:size], weight: 500,
            anchor: :middle, baseline: :auto, family: active_font_family
          )
        end
      end

      def draw_annotations(renderer, transform, plot_box)
        explicit = @annotations.select { |a| !a.respond_to?(:explicit_xytext?) || a.explicit_xytext? }
        auto_anns = @annotations.select { |a| a.respond_to?(:explicit_xytext?) && !a.explicit_xytext? && a.visible }

        explicit.each { |ann| ann.draw(renderer, transform) }

        if auto_anns.length <= 1
          auto_anns.each { |ann| ann.draw(renderer, transform) }
          return
        end

        t = theme
        items = auto_anns.filter_map do |ann|
          next unless transform.valid_point?(ann.xy[0], ann.xy[1])

          px, py = transform.data_to_px(ann.xy[0], ann.xy[1])
          sz = ann.size || 10.5
          {
            ann: ann,
            label: ann.text,
            ax: px,
            ay: py,
            r: 5.0,
            w: [ann.text.length * sz * 0.58 + 8.0, 24.0].max,
            h: sz + 5.0,
            color: ann.color || t.text_color
          }
        end
        return if items.empty?

        placed = Layout::Repel.solve(items, bounds: plot_box, iterations: 80, padding: 5.0)
        placed.each_with_index do |p, idx|
          ann = items[idx][:ann]
          col = ann.color || t.text_color
          if p[:leader_from] && p[:leader_to]
            renderer.draw_line(
              p[:leader_from][0], p[:leader_from][1],
              p[:leader_to][0], p[:leader_to][1],
              stroke: ann.arrow_color || col, stroke_width: 1.1, alpha: 0.72
            )
          end
          renderer.draw_text(
            p[:lx], p[:ly], p[:label],
            color: col, size: ann.size, weight: ann.weight,
            anchor: :middle, baseline: :central, family: active_font_family
          )
        end
      end
    end
  end
end
