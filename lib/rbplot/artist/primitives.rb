# frozen_string_literal: true

require_relative "base"
require_relative "../color"
require_relative "../data"
require_relative "../density"

module Rbplot
  module Artist
    # 2D Line plot (optionally with markers, step interpolation, smooth monotone splines, and LTTB downsampling).
    class Line2D < Base
      attr_reader :x, :y, :linewidth, :linestyle, :marker, :markersize,
                  :markercolor, :step, :smooth, :tooltips
      attr_accessor :color, :downsample

      def initialize(x, y, color:, linewidth: 2.0, linestyle: :solid,
                     marker: nil, markersize: nil, markercolor: nil,
                     step: nil, smooth: false, downsample: :auto,
                     alpha: 1.0, label: nil, zorder: 3, tooltips: true)
        super(zorder: zorder, alpha: alpha, label: label)
        @x = x
        @y = y
        @color = Color.resolve(color)
        @linewidth = linewidth.to_f
        @linestyle = StyleParser.normalize_linestyle(linestyle)
        @marker = StyleParser.normalize_marker(marker)
        @markersize = markersize ? markersize.to_f : nil
        @markercolor = markercolor ? Color.resolve(markercolor) : @color
        @step = step
        @smooth = smooth
        @downsample = downsample
        @tooltips = tooltips
      end

      def data_bounds
        cached_xy_bounds(@x, @y)
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{
          label: @label.to_s,
          kind: :line,
          color: @color,
          linewidth: @linewidth,
          linestyle: @linestyle,
          marker: @marker,
          markercolor: @markercolor
        }]
      end

      def direct_label_anchor(transform)
        return nil if @label.nil? || @label.to_s.empty? || !@visible

        (@x.length - 1).downto(0) do |i|
          xv = @x[i]
          yv = @y[i]
          next unless transform.valid_point?(xv, yv)

          px, py = transform.data_to_px(xv, yv)
          return { x: px, y: py, label: @label.to_s, color: @color }
        end
        nil
      end

      def draw(renderer, transform)
        return unless @visible
        return if @x.empty?
        return if renderer.capture_gpu(self, transform)

        # Long series are thinned before drawing (LTTB above 2,500 points, a min/max
        # envelope at twice the plot width above ENVELOPE_THRESHOLD) unless disabled.
        draw_x, draw_y = apply_downsampling(@x, @y, transform)

        # Split into contiguous finite segments (gaps on NaN / invalid log values)
        segments = []
        current = []
        draw_x.each_with_index do |xv, i|
          yv = draw_y[i]
          if transform.valid_point?(xv, yv)
            current << [xv, yv, i]
          elsif !current.empty?
            segments << current
            current = []
          end
        end
        segments << current unless current.empty?

        unless @linestyle == :none
          segments.each do |seg|
            next if seg.length < 2

            raw_data_pts = expand_step(seg)
            raw_data_pts = Data.monotone_spline(raw_data_pts) if @smooth && !@step
            pts = raw_data_pts.map { |xv, yv| transform.data_to_px(xv, yv) }
            renderer.draw_polyline(
              pts,
              stroke: @color,
              stroke_width: @linewidth,
              dasharray: @linestyle,
              alpha: @alpha
            )
          end
        end

        if @marker
          msize = @markersize || [4.0, @linewidth * 2.0].max
          segments.flatten(1).each do |xv, yv, _idx|
            px, py = transform.data_to_px(xv, yv)
            tip = @tooltips ? format_tooltip(xv, yv, transform) : nil
            renderer.draw_marker(
              px, py,
              shape: @marker,
              size: msize,
              color: @markercolor,
              alpha: @alpha,
              tooltip: tip
            )
          end
        end
      end

      # Above this many points, downsample: :auto keeps an M4 min/max envelope with two
      # buckets per pixel column instead of 1,500 LTTB points: every spike survives and the
      # cost is one pass over the data.
      ENVELOPE_THRESHOLD = 100_000

      # How the series is thinned for drawing: nil (every point), :lttb or :minmax, with
      # the number of points or buckets (plot_width in CSS pixels).
      def downsampling_plan(plot_width = 640.0)
        n = @x.length
        case @downsample
        when false, nil then nil
        when :minmax
          if n > 4000 then [:minmax, 1000]
          elsif n > 2500 then [:lttb, 1500]
          end
        when Integer then n > @downsample ? [:lttb, @downsample] : nil
        when :lttb then n > 1200 ? [:lttb, 1200] : nil
        else
          if n > ENVELOPE_THRESHOLD
            [:minmax, [(plot_width.to_f * 2).round, 200].max]
          elsif n > 2500
            [:lttb, 1500]
          end
        end
      end

      private

      def apply_downsampling(xs, ys, transform = nil)
        width = transform.respond_to?(:plot_box) ? transform.plot_box[:width] : 640.0
        kind, size = downsampling_plan(width)
        return [xs, ys] unless kind
        return Data.downsample_minmax(xs, ys, buckets: size) if kind == :minmax

        Data.downsample_lttb(xs, ys, threshold: size)
      end

      def expand_step(seg)
        return seg.map { |xv, yv, _| [xv, yv] } unless @step

        out = []
        seg.each_with_index do |(xv, yv, _), i|
          if i > 0
            px, py = seg[i - 1][0], seg[i - 1][1]
            case @step.to_sym
            when :post then out << [xv, py]
            when :pre then out << [px, yv]
            when :mid
              mid_x = (px + xv) / 2.0
              out << [mid_x, py] << [mid_x, yv]
            end
          end
          out << [xv, yv]
        end
        out
      end

      def format_tooltip(xv, yv, transform)
        x_str = transform.format_x(xv)
        y_str = transform.format_y(yv)
        prefix = @label ? "#{@label}: " : ""
        "#{prefix}(#{x_str}, #{y_str})"
      end
    end

    # Scatter plot supporting uniform or per-point sizes (`s:`), colormaps (`c:`, `cmap:`),
    # and automatic non-overlapping `ggrepel`-style point labels (`point_labels:`, `repel: true`).
    class ScatterSeries < Base
      attr_reader :x, :y, :sizes, :marker, :cmap, :cvalues, :vmin, :vmax, :edgecolor,
                  :point_labels, :repel, :label_size
      attr_accessor :color

      def initialize(x, y, color:, size: 5.0, marker: :solid_circle,
                     c: nil, cmap: :viridis, vmin: nil, vmax: nil,
                     edgecolor: nil, edgewidth: 0.7, alpha: 0.88, label: nil, zorder: 3, tooltips: true,
                     point_labels: nil, repel: true, label_size: 9.5, rasterize: :auto,
                     aggregate: :auto, density_cmap: nil, alpha_auto: false)
        super(zorder: zorder, alpha: alpha, label: label)
        @rasterize = rasterize
        @aggregate = aggregate
        @density_cmap = density_cmap
        @alpha_auto = alpha_auto
        @x = x
        @y = y
        @color = Color.resolve(color)
        @sizes = size.is_a?(Array) ? size.map(&:to_f) : Array.new(x.length, size.to_f)
        @marker = StyleParser.normalize_marker(marker) || :solid_circle
        @cmap = cmap
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
        @edgewidth = edgewidth.to_f
        @tooltips = tooltips
        @point_labels = point_labels ? point_labels.map { |v| v.nil? ? nil : v.to_s } : nil
        @repel = repel
        @label_size = label_size.to_f

        if c.is_a?(Array) && c.all? { |v| v.is_a?(Numeric) }
          @cvalues = c.map(&:to_f)
          finite_c = @cvalues.select(&:finite?)
          @vmin = vmin ? vmin.to_f : (finite_c.min || 0.0)
          @vmax = vmax ? vmax.to_f : (finite_c.max || 1.0)
          @point_colors = nil
        elsif c.is_a?(Array)
          @cvalues = nil
          @point_colors = c.map { |col| Color.resolve(col) }
        else
          @cvalues = nil
          @point_colors = nil
        end
      end

      def point_color_at(i)
        if @cvalues
          span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)
          Color.colormap(@cmap, (@cvalues[i] - @vmin) / span)
        elsif @point_colors
          @point_colors[i % @point_colors.length]
        else
          @color
        end
      end

      def colormapped?
        !@cvalues.nil?
      end

      def data_bounds
        cached_xy_bounds(@x, @y)
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{
          label: @label.to_s,
          kind: :marker,
          color: @cvalues ? Color.colormap(@cmap, 0.65) : @color,
          marker: @marker
        }]
      end

      # Above this many points, :auto rasterizes the marker layer into one embedded image
      # (on SVG, HTML, PDF and PNG). Keeps a 100k-point SVG at ~100 KB instead of ~11 MB.
      RASTER_THRESHOLD = 4_000
      RASTERIZABLE_MARKERS = %i[solid_circle dot solid_square].freeze

      def rasterize?(renderer)
        return false unless renderer.supports_images?

        case @rasterize
        when true then true
        when :auto then @x.length > RASTER_THRESHOLD && RASTERIZABLE_MARKERS.include?(@marker)
        else false
        end
      end

      # Above this many points, aggregate: :auto draws the series as a density image
      # (Rbplot::Density): one pass over the data instead of one mark per point. Chosen by
      # measurement: stamping 50k anti-aliased markers takes ~0.55 s in pure Ruby, and
      # past this many points individual markers have stopped being readable anyway.
      AGGREGATE_THRESHOLD = 50_000

      attr_reader :aggregate, :density_cmap, :density_max

      # True when the series is drawn as a density image instead of markers (aggregate:
      # true, an Integer threshold, or :auto above AGGREGATE_THRESHOLD; rasterize: false,
      # aggregate: false and per-point colour lists keep markers).
      def aggregated?
        return false if @point_colors || @aggregate == false || @aggregate.nil? || @rasterize == false

        limit = case @aggregate
                when true then 0
                when Integer then @aggregate
                else AGGREGATE_THRESHOLD
                end
        @x.length > limit
      end

      def draw(renderer, transform)
        return unless @visible
        return if renderer.capture_gpu(self, transform)
        return draw_aggregated(renderer, transform) if aggregated?
        return draw_rasterized(renderer, transform) if rasterize?(renderer)

        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin) if @cvalues
        @x.each_with_index do |xv, i|
          yv = @y[i]
          next unless transform.valid_point?(xv, yv)

          px, py = transform.data_to_px(xv, yv)
          pt_color = if @cvalues
                       t = (@cvalues[i] - @vmin) / span
                       Color.colormap(@cmap, t)
                     elsif @point_colors
                       @point_colors[i % @point_colors.length]
                     else
                       @color
                     end
          sz = @sizes[i] || @sizes.first || 5.0
          tip = if @tooltips
                  extra = @cvalues ? " [#{Ticker.trim_float(@cvalues[i], 3)}]" : ""
                  prefix = @label ? "#{@label}: " : ""
                  "#{prefix}(#{transform.format_x(xv)}, #{transform.format_y(yv)})#{extra}"
                end

          renderer.draw_marker(
            px, py,
            shape: @marker,
            size: sz,
            color: pt_color,
            edgecolor: @edgecolor,
            edgewidth: @edgewidth,
            alpha: @alpha,
            tooltip: tip
          )
        end
      end

      private

      def draw_aggregated(renderer, transform)
        box = transform.plot_box
        if renderer.supports_images?
          s = renderer.respond_to?(:density_scale) ? renderer.density_scale : 1.0
          image, @density_max, = Density.render(@x, @y, transform, box, s, density_options(s))
          renderer.draw_image(box[:x], box[:y], image.width / s, image.height / s, image)
        elsif renderer.respond_to?(:draw_density_summary)
          renderer.draw_density_summary(box[:x], box[:y], box[:width], box[:height], points: @x.length, color: @color)
        else
          draw_density_cells(renderer, transform, box)
        end
      end

      # Backends without images (terminal): coarse cells, about 60 across.
      def draw_density_cells(renderer, transform, box)
        s = 60.0 / [box[:width], box[:height], 1.0].max
        image, @density_max, = Density.render(@x, @y, transform, box, s, density_options(s).merge(radius: 0))
        rgba = image.to_rgba
        cell = 1.0 / s
        (0...image.height).each do |y|
          (0...image.width).each do |x|
            k = (y * image.width + x) * 4
            a = rgba.getbyte(k + 3)
            next if a.zero?

            hex = Color.rgb_to_hex(rgba.getbyte(k), rgba.getbyte(k + 1), rgba.getbyte(k + 2))
            renderer.draw_rect(box[:x] + x * cell, box[:y] + y * cell, cell, cell, fill: hex, alpha: a / 255.0)
          end
        end
      end

      # Shading for the density image (see Rbplot::Density): the series colour, light where
      # few points fall and deep where many do; with an explicit alpha, what that many
      # stacked markers of that opacity would show; density_cmap: colours by count.
      def density_options(scale)
        sizes = @sizes.empty? ? [5.0] : @sizes
        radius = sizes.length > 64 ? sizes.first(64).sum / 64.0 : sizes.sum / sizes.length
        radius = [radius * 0.45, 1.5].max if @marker == :dot
        opts = { radius: (radius * scale * 0.5).round.clamp(0, 8) }
        if @alpha_auto || @density_cmap
          opts[:how] = :log
          opts[:lut] = @density_cmap && !@cvalues ? Density.cmap_lut(@density_cmap) : Density.ramp_lut(@color)
        else
          opts[:how] = :stack
          opts[:stack_alpha] = @alpha.clamp(0.001, 1.0)
          opts[:lut] = Density.stack_lut(@color)
        end
        if @cvalues
          span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)
          opts.merge!(cvals: @cvalues, clut: Density.value_clut(@cmap), vmin: @vmin.to_f, span: span.to_f)
        end
        opts
      end

      def draw_rasterized(renderer, transform)
        box = transform.plot_box
        # Rasterizing costs points x marker area; drop to 1x when 2x would exceed ~6M pixel writes.
        s = renderer.raster_scale.to_f
        mean_r = @sizes.empty? ? 5.0 : @sizes.sum / @sizes.size
        s = 1.0 if s > 1.0 && @x.length * (2 * mean_r * s + 2)**2 > 6_000_000
        mono = @cvalues.nil? && @point_colors.nil? ? Color.hex_to_rgb(@color) : nil
        canvas = Raster.canvas_class.new((box[:width] * s).ceil, (box[:height] * s).ceil, mono: mono)
        shape = %i[solid_square square].include?(@marker) ? :square : :disc
        rgb_cache = {}
        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin) if @cvalues

        @x.each_with_index do |xv, i|
          yv = @y[i]
          next unless transform.valid_point?(xv, yv)

          px, py = transform.data_to_px(xv, yv)
          hex = @cvalues ? Color.colormap(@cmap, (@cvalues[i] - @vmin) / span) : point_color_at(i)
          rgb = (rgb_cache[hex] ||= Color.hex_to_rgb(hex))
          sz = @sizes[i] || @sizes.first || 5.0
          sz = [sz * 0.45, 1.5].max if @marker == :dot
          canvas.stamp((px - box[:x]) * s, (py - box[:y]) * s, sz * s, rgb, @alpha, shape: shape)
        end

        renderer.draw_image(box[:x], box[:y], canvas.width / s, canvas.height / s, canvas)
      end
    end

    # Vertical, horizontal, or polar bar chart anchored cleanly at 0 (or custom bottom/left).
    class BarSeries < Base
      attr_reader :positions, :values, :width, :color, :edgecolor, :edgewidth,
                  :orientation, :base_offsets, :show_values

      def initialize(positions, values, color:, width: 0.72, bottom: 0.0,
                     edgecolor: nil, edgewidth: 0.8, orientation: :vertical,
                     alpha: 0.92, label: nil, zorder: 2, rx: 2.0, tooltips: true,
                     show_values: false, value_fmt: nil)
        super(zorder: zorder, alpha: alpha, label: label)
        @positions = positions
        @values = values
        @width = width.to_f
        @color = color.is_a?(Array) ? color.map { |c| Color.resolve(c) } : Color.resolve(color)
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
        @edgewidth = edgewidth.to_f
        @orientation = orientation.to_sym
        @base_offsets = bottom.is_a?(Array) ? bottom.map(&:to_f) : Array.new(values.length, bottom.to_f)
        @rx = rx.to_f
        @tooltips = tooltips
        @show_values = show_values
        @value_fmt = value_fmt
      end

      def data_bounds
        return nil if @positions.empty? || @values.empty?

        half = @width / 2.0
        ends = @values.each_with_index.map { |v, i| @base_offsets[i] + v }
        val_min, val_max = Data.finite_minmax(ends + @base_offsets)
        return nil if val_min.nil?

        if @orientation == :horizontal
          { xmin: val_min, xmax: val_max, ymin: @positions.min - half, ymax: @positions.max + half }
        else
          { xmin: @positions.min - half, xmax: @positions.max + half, ymin: val_min, ymax: val_max }
        end
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        c = @color.is_a?(Array) ? @color.first : @color
        [{ label: @label.to_s, kind: :patch, color: c, edgecolor: @edgecolor }]
      end

      def draw(renderer, transform)
        return unless @visible

        if transform.respond_to?(:polar?) && transform.polar?
          draw_polar_bars(renderer, transform)
          return
        end

        half = @width / 2.0
        t = transform.theme
        @positions.each_with_index do |pos, i|
          val = @values[i]
          base = @base_offsets[i]
          top_val = base + val
          next unless val.finite? && base.finite? && pos.to_f.finite?

          # Log value axes have no zero: bars start at the bottom of the axis instead.
          value_scale = @orientation == :horizontal ? transform.xscale : transform.yscale
          if value_scale.is_a?(Scale::Log)
            next unless top_val.positive?

            axis_min = (@orientation == :horizontal ? transform.xlim : transform.ylim).min
            base = axis_min if base <= 0
          end

          fill = @color.is_a?(Array) ? @color[i % @color.length] : @color

          if @orientation == :horizontal
            x0, y0 = transform.data_to_px(base, pos - half)
            x1, y1 = transform.data_to_px(top_val, pos + half)
          else
            x0, y0 = transform.data_to_px(pos - half, base)
            x1, y1 = transform.data_to_px(pos + half, top_val)
          end

          next unless x0.finite? && x1.finite? && y0.finite? && y1.finite?

          rx = [x0, x1].min
          ry = [y0, y1].min
          rw = (x1 - x0).abs
          rh = (y1 - y0).abs
          tip = @tooltips ? "#{@label ? "#{@label}: " : ""}#{Ticker.trim_float(val, 3)}" : nil
          # Styles that round bars round only the end that carries the value (Backends::Effects).
          if renderer.respond_to?(:bar_end=)
            renderer.bar_end = @orientation == :horizontal ? (x1 >= x0 ? :right : :left) : (y1 <= y0 ? :top : :bottom)
          end

          renderer.draw_rect(
            rx, ry, rw, rh,
            fill: fill,
            stroke: @edgecolor,
            stroke_width: @edgecolor ? @edgewidth : 0,
            alpha: @alpha,
            rx: @rx,
            tooltip: tip
          )

          next unless @show_values

          lbl = format_bar_value(val, transform)
          if @orientation == :horizontal
            vx = val >= 0 ? (rx + rw + 5.0) : (rx - 5.0)
            vy = ry + rh / 2.0
            renderer.draw_text(vx, vy, lbl, color: t.text_color, size: t.tick_size * 0.92,
                               weight: 600, anchor: val >= 0 ? :start : :end,
                               baseline: :central, tabular_nums: true)
          else
            vx = rx + rw / 2.0
            vy = val >= 0 ? (ry - 5.0) : (ry + rh + 12.0)
            renderer.draw_text(vx, vy, lbl, color: t.text_color, size: t.tick_size * 0.92,
                               weight: 600, anchor: :middle, tabular_nums: true)
          end
        end
      end

      private

      def draw_polar_bars(renderer, transform)
        half_rad = @width / 2.0
        @positions.each_with_index do |theta, i|
          val = @values[i]
          base = @base_offsets[i]
          next unless val.finite? && base.finite?

          fill = @color.is_a?(Array) ? @color[i % @color.length] : @color
          inner_r = transform.radius_to_px(base)
          outer_r = transform.radius_to_px(base + val)
          a0 = transform.theta_to_screen_deg(theta - half_rad)
          a1 = transform.theta_to_screen_deg(theta + half_rad)
          # Ensure clockwise sweep for SVG draw_wedge convention (start_deg -> end_deg decreases)
          start_deg, end_deg = a0 >= a1 ? [a0, a1] : [a1, a0]
          tip = @tooltips ? "#{@label ? "#{@label}: " : ""}#{Ticker.trim_float(val, 3)}" : nil
          renderer.draw_wedge(
            transform.cx, transform.cy, inner_r, outer_r, start_deg, end_deg,
            fill: fill, stroke: @edgecolor || transform.theme.axes_facecolor,
            stroke_width: @edgecolor ? @edgewidth : 1.0, alpha: @alpha, tooltip: tip
          )
        end
      end

      def format_bar_value(val, transform)
        return @value_fmt.call(val).to_s if @value_fmt.respond_to?(:call)
        return format(@value_fmt, val) if @value_fmt.is_a?(String)

        @orientation == :horizontal ? transform.format_x(val) : transform.format_y(val)
      end
    end

    # Cumulative stacked bar chart (anchored cleanly at 0.0, supporting positive & negative values).
    class StackedBarSeries < Base
      attr_reader :rows, :colors, :labels, :width, :gap, :edgecolor, :edgewidth

      def initialize(rows, colors:, labels: nil, width: 0.72, gap: 0.28,
                     edgecolor: nil, edgewidth: 0.8, alpha: 0.92, zorder: 2, tooltips: true)
        super(zorder: zorder, alpha: alpha)
        raise InvalidDataError, "Stacked bar data cannot be empty" if rows.nil? || rows.empty?

        @rows = rows.map { |r| Data.to_array(r).map(&:to_f) }
        @ncols = @rows.first.length
        unless @rows.all? { |r| r.length == @ncols }
          raise InvalidDataError, "All series in stacked_bar must have equal length"
        end

        @colors = colors.map { |c| Color.resolve(c) }
        @labels = labels
        @width = width.to_f
        @gap = gap.to_f
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
        @edgewidth = edgewidth.to_f
        @tooltips = tooltips
      end

      def data_bounds
        return nil if @ncols.zero?

        step = @width + @gap
        ymin = 0.0
        ymax = 0.0
        @ncols.times do |i|
          pos_sum = 0.0
          neg_sum = 0.0
          @rows.each do |row|
            v = row[i]
            if v >= 0
              pos_sum += v
            else
              neg_sum += v
            end
          end
          ymax = pos_sum if pos_sum > ymax
          ymin = neg_sum if neg_sum < ymin
        end

        {
          xmin: -@width / 2.0,
          xmax: (@ncols - 1) * step + @width / 2.0,
          ymin: ymin,
          ymax: ymax
        }
      end

      def legend_entries
        return [] unless @labels

        @labels.each_with_index.map do |lbl, idx|
          { label: lbl.to_s, kind: :patch, color: @colors[idx % @colors.length], edgecolor: @edgecolor }
        end
      end

      def draw(renderer, transform)
        return unless @visible

        step = @width + @gap
        half = @width / 2.0

        @ncols.times do |i|
          cx = i * step
          pos_base = 0.0
          neg_base = 0.0

          @rows.each_with_index do |row, j|
            v = row[i]
            next unless v.finite?

            if v >= 0
              y_lo = pos_base
              y_hi = pos_base + v
              pos_base = y_hi
            else
              y_lo = neg_base + v
              y_hi = neg_base
              neg_base = y_lo
            end

            x0, py0 = transform.data_to_px(cx - half, y_lo)
            x1, py1 = transform.data_to_px(cx + half, y_hi)
            col = @colors[j % @colors.length]
            lbl = @labels ? @labels[j] : "Series #{j + 1}"
            tip = @tooltips ? "#{lbl}: #{Ticker.trim_float(v, 3)}" : nil
            if renderer.respond_to?(:bar_end=)
              # Only the outermost segment of a stack is rounded; inner joins stay square.
              outer = @rows[(j + 1)..].none? { |r| r[i].is_a?(Numeric) && r[i].finite? && (v >= 0 ? r[i].positive? : r[i].negative?) }
              renderer.bar_end = outer ? (v >= 0 ? :top : :bottom) : :none
            end

            renderer.draw_rect(
              [x0, x1].min, [py0, py1].min, (x1 - x0).abs, (py1 - py0).abs,
              fill: col,
              stroke: @edgecolor,
              stroke_width: @edgecolor ? @edgewidth : 0,
              alpha: @alpha,
              tooltip: tip
            )
          end
        end
      end
    end

    # Depth-sorted overlapping stacked bars (`stacked_bar_z`).
    class StackedBarZSeries < StackedBarSeries
      def data_bounds
        return nil if @ncols.zero?

        step = @width + @gap
        all_vals = @rows.flatten.select(&:finite?)
        {
          xmin: -@width / 2.0,
          xmax: (@ncols - 1) * step + @width / 2.0,
          ymin: [0.0, all_vals.min || 0.0].min,
          ymax: [0.0, all_vals.max || 0.0].max
        }
      end

      def draw(renderer, transform)
        return unless @visible

        step = @width + @gap
        half = @width / 2.0

        @ncols.times do |i|
          cx = i * step
          indexed = @rows.each_with_index.map { |r, j| [r[i], j] }
          # Draw tallest absolute bars in back, shortest in front
          indexed.sort_by { |v, _| -v.abs }.each do |v, j|
            next unless v.finite?

            x0, py0 = transform.data_to_px(cx - half, 0.0)
            x1, py1 = transform.data_to_px(cx + half, v)
            col = @colors[j % @colors.length]
            lbl = @labels ? @labels[j] : "Series #{j + 1}"
            tip = @tooltips ? "#{lbl}: #{Ticker.trim_float(v, 3)}" : nil

            renderer.draw_rect(
              [x0, x1].min, [py0, py1].min, (x1 - x0).abs, (py1 - py0).abs,
              fill: col,
              stroke: @edgecolor,
              stroke_width: @edgecolor ? @edgewidth : 0,
              alpha: @alpha,
              tooltip: tip
            )
          end
        end
      end
    end

    # Histogram computed directly in Ruby with configurable bins, density, and cumulative mode.
    class HistogramSeries < Base
      attr_reader :edges, :counts, :color, :edgecolor

      def finish_counts(raw_counts, total, density, cumulative)
        if cumulative
          running = 0
          raw_counts = raw_counts.map { |c| running += c }
        end
        @counts = if density
                    raw_counts.each_with_index.map do |c, i|
                      w = @edges[i + 1] - @edges[i]
                      w > 0 ? c / (total * w) : 0.0
                    end
                  else
                    raw_counts.map(&:to_f)
                  end
      end
      private :finish_counts

      def initialize(values, color:, bins: :auto, range: nil, density: false, cumulative: false,
                     edgecolor: "#ffffff", edgewidth: 1.0, alpha: 0.85, label: nil, zorder: 2, tooltips: true,
                     binned: nil)
        super(zorder: zorder, alpha: alpha, label: label)
        if binned # counts computed elsewhere (SQL.histogram)
          @edges = binned[:edges].map(&:to_f)
          finish_counts(binned[:counts].map(&:to_i), binned[:counts].sum.to_f, density, cumulative)
          @color = Color.resolve(color)
          @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
          @edgewidth = edgewidth.to_f
          @tooltips = tooltips
          return
        end
        arr = Data.to_array(values).compact.map(&:to_f).select(&:finite?)
        raise InvalidDataError, "Histogram requires at least one finite value" if arr.empty?

        lo, hi = range ? [range[0].to_f, range[1].to_f] : [arr.min, arr.max]
        if (hi - lo).abs < 1e-12
          lo -= 0.5
          hi += 0.5
        end

        if bins.is_a?(Array)
          @edges = bins.map(&:to_f).sort
          nbins = @edges.length - 1
          raise InvalidDataError, "Explicit bin edges require at least 2 values" if nbins < 1
        else
          nbins = if bins == :auto
                    # Sturges' rule bounded reasonably
                    [(Math.log2(arr.length).ceil + 1), 5].max.clamp(5, 40)
                  else
                    [bins.to_i, 1].max
                  end
          bin_w = (hi - lo) / nbins.to_f
          @edges = (0..nbins).map { |i| lo + i * bin_w }
          # lo + nbins * w can round to just below the maximum, which would then be dropped.
          @edges[-1] = hi
        end

        raw_counts = Array.new(@edges.length - 1, 0)
        arr.each do |v|
          next if v < @edges.first || v > @edges.last

          idx = @edges.bsearch_index { |e| e > v }
          bin_i = idx ? idx - 1 : @edges.length - 2
          bin_i = bin_i.clamp(0, raw_counts.length - 1)
          raw_counts[bin_i] += 1
        end

        finish_counts(raw_counts, arr.length.to_f, density, cumulative)

        @color = Color.resolve(color)
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : nil
        @edgewidth = edgewidth.to_f
        @tooltips = tooltips
      end

      def data_bounds
        { xmin: @edges.first, xmax: @edges.last, ymin: 0.0, ymax: @counts.max || 1.0 }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :patch, color: @color, edgecolor: @edgecolor }]
      end

      def draw(renderer, transform)
        return unless @visible

        @counts.each_with_index do |c, i|
          x0, y0 = transform.data_to_px(@edges[i], 0.0)
          x1, y1 = transform.data_to_px(@edges[i + 1], c)
          tip = @tooltips ? "[#{Ticker.trim_float(@edges[i], 2)}, #{Ticker.trim_float(@edges[i + 1], 2)}]: #{Ticker.trim_float(c, 3)}" : nil

          renderer.draw_rect(
            [x0, x1].min, [y0, y1].min, (x1 - x0).abs, (y1 - y0).abs,
            fill: @color,
            stroke: @edgecolor,
            stroke_width: @edgecolor ? @edgewidth : 0,
            alpha: @alpha,
            tooltip: tip
          )
        end
      end
    end

    # Shaded area / fill_between plot (for confidence bands, revenue areas, envelopes).
    class AreaSeries < Base
      attr_reader :x, :y1, :y2, :color, :edgecolor, :linewidth

      def initialize(x, y1, y2 = 0.0, color:, edgecolor: nil, linewidth: 1.5,
                     alpha: 0.28, gradient: :auto, smooth: false, label: nil, zorder: 1)
        super(zorder: zorder, alpha: alpha, label: label)
        @x = x
        @y1 = y1
        @y2 = y2.is_a?(Array) ? y2.map(&:to_f) : Array.new(x.length, y2.to_f)
        @color = Color.resolve(color)
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : @color
        @linewidth = linewidth.to_f
        @gradient = gradient
        @smooth = smooth
      end

      def data_bounds
        xs = @x.select(&:finite?)
        ys = (@y1 + @y2).select(&:finite?)
        return nil if xs.empty? || ys.empty?

        { xmin: xs.min, xmax: xs.max, ymin: ys.min, ymax: ys.max }
      end

      def zero_anchored?
        @y2.all?(&:zero?) && @y1.all? { |v| v >= 0.0 }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :patch, color: @color, edgecolor: @edgecolor }]
      end

      def direct_label_anchor(transform)
        return nil if @label.nil? || @label.to_s.empty? || !@visible

        (@x.length - 1).downto(0) do |i|
          next unless transform.valid_point?(@x[i], @y1[i])

          px, py = transform.data_to_px(@x[i], @y1[i])
          return { x: px, y: py, label: @label.to_s, color: @edgecolor || @color }
        end
        nil
      end

      def draw(renderer, transform)
        return unless @visible
        return if @x.length < 2

        upper_data = []
        lower_data = []
        @x.each_with_index do |xv, i|
          next unless transform.valid_point?(xv, @y1[i]) && transform.valid_point?(xv, @y2[i])

          upper_data << [xv, @y1[i]]
          lower_data << [xv, @y2[i]]
        end
        return if upper_data.length < 2

        if @smooth
          upper_data = Data.monotone_spline(upper_data)
          lower_data = Data.monotone_spline(lower_data)
        end

        upper = upper_data.map { |xv, yv| transform.data_to_px(xv, yv) }
        lower = lower_data.map { |xv, yv| transform.data_to_px(xv, yv) }

        poly = upper + lower.reverse
        use_gradient = (@gradient == :auto) ? (transform.theme.area_gradient && !transform.respond_to?(:polar?)) : @gradient
        if use_gradient && renderer.respond_to?(:draw_area_gradient)
          renderer.draw_area_gradient(poly, color: @color, top_alpha: [@alpha, 0.28].min, bottom_alpha: 0.02)
        else
          renderer.draw_polygon(poly, fill: @color, stroke: nil, alpha: @alpha)
        end

        if @linewidth > 0 && @edgecolor
          renderer.draw_polyline(upper, stroke: @edgecolor, stroke_width: @linewidth, alpha: [1.0, @alpha + 0.6].min)
        end
      end
    end

    # Closed filled polygon (ideal for polar radar charts & shaded Cartesian regions).
    class FillSeries < Base
      attr_reader :x, :y, :color, :edgecolor, :linewidth

      def initialize(x, y, color:, edgecolor: nil, linewidth: 1.8, alpha: 0.24, label: nil, zorder: 2)
        super(zorder: zorder, alpha: alpha, label: label)
        @x = x
        @y = y
        @color = Color.resolve(color)
        @edgecolor = edgecolor ? Color.resolve(edgecolor) : @color
        @linewidth = linewidth.to_f
      end

      def data_bounds
        xs = @x.select(&:finite?)
        ys = @y.select(&:finite?)
        return nil if xs.empty? || ys.empty?

        { xmin: xs.min, xmax: xs.max, ymin: ys.min, ymax: ys.max }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :patch, color: @color, edgecolor: @edgecolor }]
      end

      def draw(renderer, transform)
        return unless @visible
        return if @x.length < 3

        pts = @x.each_with_index.filter_map do |xv, i|
          transform.data_to_px(xv, @y[i]) if transform.valid_point?(xv, @y[i])
        end
        return if pts.length < 3

        renderer.draw_polygon(pts, fill: @color, stroke: nil, alpha: @alpha)
        if @linewidth > 0 && @edgecolor
          renderer.draw_polyline(pts + [pts.first], stroke: @edgecolor, stroke_width: @linewidth, alpha: 0.95)
        end
      end
    end

    # Statistical Box-and-Whisker plot.
    class BoxPlotSeries < Base
      attr_reader :stats, :positions, :color, :width

      def initialize(datasets, positions: nil, color:, median_color: nil,
                     edgecolor: "#1e293b", width: 0.45, whis: 1.5, alpha: 0.85,
                     showfliers: true, zorder: 3, stats: nil)
        super(zorder: zorder, alpha: alpha)
        @stats = if stats # computed elsewhere (SQL.box_stats)
                   stats
                 else
                   list = datasets.first.is_a?(Array) ? datasets : [datasets]
                   list.map { |ds| Data.boxplot_stats(ds, whis: whis) }
                 end
        @positions = positions ? positions.map(&:to_f) : (1..@stats.length).map(&:to_f)
        @color = color.is_a?(Array) ? color.map { |c| Color.resolve(c) } : Color.resolve(color)
        # nil: the theme's ink colour, which reads on any box fill and flips in dark mode.
        @median_color = median_color ? Color.resolve(median_color) : nil
        @edgecolor = Color.resolve(edgecolor)
        @width = width.to_f
        @showfliers = showfliers
      end

      def data_bounds
        return nil if @stats.empty?

        half = @width / 2.0
        {
          xmin: @positions.min - half - 0.3,
          xmax: @positions.max + half + 0.3,
          ymin: @stats.map { |s| s[:min] }.min,
          ymax: @stats.map { |s| s[:max] }.max
        }
      end

      def draw(renderer, transform)
        return unless @visible

        half = @width / 2.0
        cap_half = half * 0.55

        @stats.each_with_index do |st, i|
          pos = @positions[i]
          fill = @color.is_a?(Array) ? @color[i % @color.length] : @color

          # Whiskers
          wx, wy_lo = transform.data_to_px(pos, st[:whisker_low])
          _, wy_q1 = transform.data_to_px(pos, st[:q1])
          _, wy_q3 = transform.data_to_px(pos, st[:q3])
          _, wy_hi = transform.data_to_px(pos, st[:whisker_high])
          renderer.draw_line(wx, wy_lo, wx, wy_q1, stroke: @edgecolor, stroke_width: 1.3)
          renderer.draw_line(wx, wy_q3, wx, wy_hi, stroke: @edgecolor, stroke_width: 1.3)

          # Caps
          cx0, _ = transform.data_to_px(pos - cap_half, st[:q1])
          cx1, _ = transform.data_to_px(pos + cap_half, st[:q1])
          renderer.draw_line(cx0, wy_lo, cx1, wy_lo, stroke: @edgecolor, stroke_width: 1.3)
          renderer.draw_line(cx0, wy_hi, cx1, wy_hi, stroke: @edgecolor, stroke_width: 1.3)

          # IQR Box
          bx0, by0 = transform.data_to_px(pos - half, st[:q1])
          bx1, by1 = transform.data_to_px(pos + half, st[:q3])
          tip = "Q1: #{Ticker.trim_float(st[:q1], 2)}, Median: #{Ticker.trim_float(st[:median], 2)}, Q3: #{Ticker.trim_float(st[:q3], 2)}"
          renderer.draw_rect(
            [bx0, bx1].min, [by0, by1].min, (bx1 - bx0).abs, (by1 - by0).abs,
            fill: fill, stroke: @edgecolor, stroke_width: 1.3, alpha: @alpha, rx: 1.5, tooltip: tip
          )

          # Median line
          _, my = transform.data_to_px(pos, st[:median])
          renderer.draw_line(bx0, my, bx1, my, stroke: @median_color || transform.theme.title_color, stroke_width: 2.2)

          # Outliers
          if @showfliers
            st[:outliers].each do |ov|
              ox, oy = transform.data_to_px(pos, ov)
              renderer.draw_marker(ox, oy, shape: :circle, size: 3.5, color: @edgecolor, alpha: 0.85,
                                   tooltip: "Outlier: #{Ticker.trim_float(ov, 2)}")
            end
          end
        end
      end
    end

    # Financial OHLC Candlestick chart.
    class CandlestickSeries < Base
      attr_reader :positions, :open, :high, :low, :close, :up_color, :down_color, :width

      def initialize(open_vals, high_vals, low_vals, close_vals,
                     x: nil, width: 0.65, gap: 0.35,
                     up_color: "#10b981", down_color: "#ef4444",
                     up_line_color: "#065f46", down_line_color: "#991b1b",
                     alpha: 0.95, label: nil, zorder: 3, tooltips: true)
        super(zorder: zorder, alpha: alpha, label: label)
        @open = Data.to_array(open_vals).map(&:to_f)
        @high = Data.to_array(high_vals).map(&:to_f)
        @low = Data.to_array(low_vals).map(&:to_f)
        @close = Data.to_array(close_vals).map(&:to_f)

        n = @open.length
        unless [@high.length, @low.length, @close.length].all? { |l| l == n }
          raise InvalidDataError, "Candlestick open, high, low, close arrays must have equal length"
        end

        @width = width.to_f
        step = @width + gap.to_f
        @positions = if x
                       xs = Data.to_array(x)
                       if xs.all? { |v| Scale::DateTime.temporal?(v) }
                         xs.map { |v| Scale::DateTime.to_epoch(v) }
                       else
                         xs.map(&:to_f)
                       end
                     else
                       (0...n).map { |i| i * step }
                     end

        # Auto-scale candle width for datetime or custom x spacing
        if x && @positions.length > 1
          min_dx = @positions.each_cons(2).map { |a, b| (b - a).abs }.select { |d| d > 0 }.min
          @body_width = min_dx ? min_dx * 0.62 : @width
        else
          @body_width = @width
        end

        @up_color = Color.resolve(up_color)
        @down_color = Color.resolve(down_color)
        @up_line_color = Color.resolve(up_line_color)
        @down_line_color = Color.resolve(down_line_color)
        @tooltips = tooltips
      end

      def data_bounds
        return nil if @open.empty?

        half = @body_width / 2.0
        {
          xmin: @positions.min - half,
          xmax: @positions.max + half,
          ymin: (@low + @open + @close).min,
          ymax: (@high + @open + @close).max
        }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :patch, color: @up_color, edgecolor: @up_line_color }]
      end

      def draw(renderer, transform)
        return unless @visible

        half = @body_width / 2.0
        @positions.each_with_index do |pos, i|
          o, h, l, c = @open[i], @high[i], @low[i], @close[i]
          up = c >= o
          fill = up ? @up_color : @down_color
          stroke = up ? @up_line_color : @down_line_color

          # High-low wick
          wx, wy_lo = transform.data_to_px(pos, l)
          _, wy_hi = transform.data_to_px(pos, h)
          renderer.draw_line(wx, wy_lo, wx, wy_hi, stroke: stroke, stroke_width: 1.4, alpha: @alpha)

          # Open-close body
          bx0, by0 = transform.data_to_px(pos - half, o)
          bx1, by1 = transform.data_to_px(pos + half, c)
          bh = [(by1 - by0).abs, 1.5].max
          by = (by1 - by0).abs < 1.5 ? [by0, by1].min - 0.75 : [by0, by1].min
          tip = @tooltips ? "O:#{Ticker.trim_float(o, 2)} H:#{Ticker.trim_float(h, 2)} L:#{Ticker.trim_float(l, 2)} C:#{Ticker.trim_float(c, 2)}" : nil

          renderer.draw_rect(
            [bx0, bx1].min, by, (bx1 - bx0).abs, bh,
            fill: fill, stroke: stroke, stroke_width: 1.0, alpha: @alpha, rx: 1.0, tooltip: tip
          )
        end
      end
    end

    # Error bar plot supporting symmetric or asymmetric yerr and xerr with optional line & markers.
    class ErrorBarSeries < Base
      attr_reader :x, :y, :yerr, :xerr, :color

      def initialize(x, y, yerr: nil, xerr: nil, color:, ecolor: nil,
                     linewidth: 1.8, elinewidth: 1.3, capsize: 4.0,
                     marker: :solid_circle, markersize: 4.5, linestyle: :solid,
                     alpha: 1.0, label: nil, zorder: 3)
        super(zorder: zorder, alpha: alpha, label: label)
        @x = x
        @y = y
        @yerr = normalize_err(yerr, x.length)
        @xerr = normalize_err(xerr, x.length)
        @color = Color.resolve(color)
        @ecolor = ecolor ? Color.resolve(ecolor) : @color
        @linewidth = linewidth.to_f
        @elinewidth = elinewidth.to_f
        @capsize = capsize.to_f
        @marker = StyleParser.normalize_marker(marker)
        @markersize = markersize.to_f
        @linestyle = StyleParser.normalize_linestyle(linestyle)
      end

      def data_bounds
        return nil if @x.empty?

        xs = @x.dup
        ys = @y.dup
        if @yerr
          @y.each_with_index do |v, i|
            ys << (v - @yerr[0][i]) << (v + @yerr[1][i])
          end
        end
        if @xerr
          @x.each_with_index do |v, i|
            xs << (v - @xerr[0][i]) << (v + @xerr[1][i])
          end
        end
        xmin, xmax = Data.finite_minmax(xs)
        ymin, ymax = Data.finite_minmax(ys)
        return nil if xmin.nil? || ymin.nil?

        { xmin: xmin, xmax: xmax, ymin: ymin, ymax: ymax }
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :line, color: @color, linewidth: @linewidth, linestyle: @linestyle, marker: @marker }]
      end

      def draw(renderer, transform)
        return unless @visible

        # Connecting line
        unless @linestyle == :none || @x.length < 2
          pts = @x.each_with_index.filter_map do |xv, i|
            transform.data_to_px(xv, @y[i]) if transform.valid_point?(xv, @y[i])
          end
          renderer.draw_polyline(pts, stroke: @color, stroke_width: @linewidth, dasharray: @linestyle, alpha: @alpha) if pts.length >= 2
        end

        @x.each_with_index do |xv, i|
          yv = @y[i]
          next unless transform.valid_point?(xv, yv)

          px, py = transform.data_to_px(xv, yv)

          if @yerr
            _, y_lo = transform.data_to_px(xv, yv - @yerr[0][i])
            _, y_hi = transform.data_to_px(xv, yv + @yerr[1][i])
            renderer.draw_line(px, y_lo, px, y_hi, stroke: @ecolor, stroke_width: @elinewidth, alpha: @alpha)
            if @capsize > 0
              renderer.draw_line(px - @capsize, y_lo, px + @capsize, y_lo, stroke: @ecolor, stroke_width: @elinewidth, alpha: @alpha)
              renderer.draw_line(px - @capsize, y_hi, px + @capsize, y_hi, stroke: @ecolor, stroke_width: @elinewidth, alpha: @alpha)
            end
          end

          if @xerr
            x_lo, _ = transform.data_to_px(xv - @xerr[0][i], yv)
            x_hi, _ = transform.data_to_px(xv + @xerr[1][i], yv)
            renderer.draw_line(x_lo, py, x_hi, py, stroke: @ecolor, stroke_width: @elinewidth, alpha: @alpha)
            if @capsize > 0
              renderer.draw_line(x_lo, py - @capsize, x_lo, py + @capsize, stroke: @ecolor, stroke_width: @elinewidth, alpha: @alpha)
              renderer.draw_line(x_hi, py - @capsize, x_hi, py + @capsize, stroke: @ecolor, stroke_width: @elinewidth, alpha: @alpha)
            end
          end

          if @marker
            renderer.draw_marker(px, py, shape: @marker, size: @markersize, color: @color, alpha: @alpha)
          end
        end
      end

      private

      def normalize_err(err, n)
        return nil if err.nil?

        if err.is_a?(Numeric)
          v = Array.new(n, err.to_f.abs)
          [v, v]
        elsif err.is_a?(Array) && err.length == 2 && err[0].is_a?(Array) && err[1].is_a?(Array)
          [err[0].map { |v| v.to_f.abs }, err[1].map { |v| v.to_f.abs }]
        else
          v = Data.to_array(err).map { |x| x.to_f.abs }
          [v, v]
        end.tap do |lo, hi|
          unless lo.length == n && hi.length == n
            raise InvalidDataError, "error bars need one value per point (#{n}), got #{lo.length}"
          end
        end
      end
    end

    # 2D Heatmap / imshow matrix plot with colormap and optional cell annotations.
    class HeatmapSeries < Base
      attr_reader :matrix, :nrows, :ncols, :cmap, :vmin, :vmax, :annotate, :fmt

      def initialize(matrix, cmap: :viridis, vmin: nil, vmax: nil,
                     annotate: false, fmt: :auto, alpha: 1.0, zorder: 1)
        super(zorder: zorder, alpha: alpha)
        @matrix = Data.to_matrix(matrix)
        raise InvalidDataError, "Heatmap requires a non-empty 2D array" if @matrix.empty? || @matrix.first.empty?

        @nrows = @matrix.length
        @ncols = @matrix.first.length
        @cmap = cmap.to_sym
        vals = @matrix.flatten.select(&:finite?)
        @vmin = vmin ? vmin.to_f : (vals.min || 0.0)
        @vmax = vmax ? vmax.to_f : (vals.max || 1.0)
        @annotate = annotate
        @fmt = fmt
      end

      def colormapped?
        true
      end

      def data_bounds
        { xmin: -0.5, xmax: @ncols - 0.5, ymin: -0.5, ymax: @nrows - 0.5 }
      end

      def draw(renderer, transform)
        return unless @visible

        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)
        @matrix.each_with_index do |row, r|
          # Row 0 sits at the top of the heatmap (like Matplotlib imshow)
          y_center = (@nrows - 1) - r
          row.each_with_index do |val, c|
            next unless val.finite?

            t = (val - @vmin) / span
            fill = Color.colormap(@cmap, t)
            x0, y0 = transform.data_to_px(c - 0.5, y_center - 0.5)
            x1, y1 = transform.data_to_px(c + 0.5, y_center + 0.5)
            rx = [x0, x1].min
            ry = [y0, y1].min
            rw = (x1 - x0).abs
            rh = (y1 - y0).abs
            tip = "Row #{r}, Col #{c}: #{Ticker.trim_float(val, 3)}"

            renderer.draw_rect(rx, ry, rw, rh, fill: fill, stroke: fill, stroke_width: 0.4, alpha: @alpha, tooltip: tip)

            if @annotate
              text_color = Color.accessible_text_on(fill)
              label_str = if @fmt == :auto
                            whole = @matrix.flatten.compact.all? { |v| v.to_f.finite? && v.to_f == v.to_f.round }
                            whole ? val.round.to_s : format("%.2f", val)
                          elsif @fmt
                            format(@fmt, val)
                          else
                            Ticker.trim_float(val, 2)
                          end
              font_sz = [[rw, rh].min * 0.28, 12.0].min.clamp(8.0, 12.0)
              renderer.draw_text(
                rx + rw / 2.0, ry + rh / 2.0, label_str,
                color: text_color, size: font_sz, anchor: :middle, baseline: :central,
                weight: 600, tabular_nums: true
              )
            end
          end
        end
      end
    end

    # Pie and Donut chart.
    class PieSeries < Base
      attr_reader :values, :labels, :colors, :donut, :explode, :startangle, :autopct

      def initialize(values, labels: nil, colors:, donut: 0.0, explode: nil,
                     startangle: 90.0, autopct: "%1.0f%%", edgecolor: "#ffffff",
                     edgewidth: 1.5, alpha: 0.95, zorder: 2)
        super(zorder: zorder, alpha: alpha)
        @values = Data.to_array(values).map { |v| v.nil? ? 0.0 : v.to_f }
        raise InvalidDataError, "Pie chart values must be non-negative" if @values.any? { |v| v.finite? && v.negative? }

        # NaN / Infinity slices have no meaningful share; draw them as empty.
        @values = @values.map { |v| v.finite? ? v : 0.0 }
        raise InvalidDataError, "Pie chart requires positive values" if @values.empty? || @values.sum <= 0

        @labels = labels ? labels.map(&:to_s) : nil
        @colors = colors.map { |c| Color.resolve(c) }
        @donut = donut.to_f.clamp(0.0, 0.85)
        @explode = explode ? explode.map(&:to_f) : Array.new(@values.length, 0.0)
        @startangle = startangle.to_f
        @autopct = autopct
        @edgecolor = Color.resolve(edgecolor)
        @edgewidth = edgewidth.to_f
      end

      def pie?
        true
      end

      def data_bounds
        { xmin: -1.25, xmax: 1.25, ymin: -1.25, ymax: 1.25 }
      end

      def legend_entries
        return [] unless @labels

        @labels.each_with_index.map do |lbl, i|
          { label: lbl, kind: :patch, color: @colors[i % @colors.length], edgecolor: @edgecolor }
        end
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        cx = box[:x] + box[:width] / 2.0
        cy = box[:y] + box[:height] / 2.0
        radius = [box[:width], box[:height]].min * 0.42
        inner_r = radius * @donut
        total = @values.sum.to_f

        angle = @startangle
        @values.each_with_index do |val, i|
          next if val <= 0

          sweep = (val / total) * 360.0
          mid_rad = (angle - sweep / 2.0) * Math::PI / 180.0
          exp = (@explode[i] || 0.0) * radius
          scx = cx + Math.cos(mid_rad) * exp
          scy = cy - Math.sin(mid_rad) * exp
          col = @colors[i % @colors.length]
          pct = (val / total) * 100.0
          lbl = @labels ? @labels[i] : "Slice #{i + 1}"
          tip = "#{lbl}: #{Ticker.trim_float(val, 2)} (#{format('%.1f%%', pct)})"

          renderer.draw_wedge(
            scx, scy, inner_r, radius, angle, angle - sweep,
            fill: col, stroke: @edgecolor, stroke_width: @edgewidth, alpha: @alpha, tooltip: tip
          )

          if @autopct && sweep >= 14.0
            label_r = inner_r > 0 ? (inner_r + radius) / 2.0 : radius * 0.64
            lx = scx + Math.cos(mid_rad) * label_r
            ly = scy - Math.sin(mid_rad) * label_r
            txt = @autopct.respond_to?(:call) ? @autopct.call(pct) : format(@autopct, pct)
            tcol = Color.accessible_text_on(col)
            renderer.draw_text(lx, ly, txt, color: tcol, size: 10.5, anchor: :middle,
                               baseline: :central, weight: 600, tabular_nums: true)
          end

          angle -= sweep
        end
      end
    end

    # Horizontal or vertical reference line across the entire axes (axhline / axvline).
    class ReferenceLine < Base
      def initialize(orientation:, value:, color: "#64748b", linewidth: 1.3,
                     linestyle: :dashed, alpha: 0.85, label: nil, zorder: 2)
        super(zorder: zorder, alpha: alpha, label: label)
        @orientation = orientation.to_sym
        @value = Scale::DateTime.temporal?(value) ? Scale::DateTime.to_epoch(value) : value.to_f
        @color = Color.resolve(color)
        @linewidth = linewidth.to_f
        @linestyle = StyleParser.normalize_linestyle(linestyle)
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :line, color: @color, linewidth: @linewidth, linestyle: @linestyle }]
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        if @orientation == :horizontal
          return unless transform.yscale.valid_value?(@value)

          _, py = transform.data_to_px(transform.xlim[0], @value)
          renderer.draw_line(box[:x], py, box[:x] + box[:width], py,
                             stroke: @color, stroke_width: @linewidth, dasharray: @linestyle, alpha: @alpha)
        else
          return unless transform.xscale.valid_value?(@value)

          px, _ = transform.data_to_px(@value, transform.ylim[0])
          renderer.draw_line(px, box[:y], px, box[:y] + box[:height],
                             stroke: @color, stroke_width: @linewidth, dasharray: @linestyle, alpha: @alpha)
        end
      end
    end

    # Shaded horizontal or vertical highlight band (axhspan / axvspan).
    class ReferenceSpan < Base
      def initialize(orientation:, vmin:, vmax:, color: "#fef08a", alpha: 0.3, label: nil, zorder: 0)
        super(zorder: zorder, alpha: alpha, label: label)
        @orientation = orientation.to_sym
        @vmin = Scale::DateTime.temporal?(vmin) ? Scale::DateTime.to_epoch(vmin) : vmin.to_f
        @vmax = Scale::DateTime.temporal?(vmax) ? Scale::DateTime.to_epoch(vmax) : vmax.to_f
        @color = Color.resolve(color)
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :patch, color: @color }]
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        if @orientation == :horizontal
          _, py0 = transform.data_to_px(transform.xlim[0], @vmin)
          _, py1 = transform.data_to_px(transform.xlim[0], @vmax)
          renderer.draw_rect(box[:x], [py0, py1].min, box[:width], (py1 - py0).abs,
                             fill: @color, stroke: nil, alpha: @alpha)
        else
          px0, _ = transform.data_to_px(@vmin, transform.ylim[0])
          px1, _ = transform.data_to_px(@vmax, transform.ylim[0])
          renderer.draw_rect([px0, px1].min, box[:y], (px1 - px0).abs, box[:height],
                             fill: @color, stroke: nil, alpha: @alpha)
        end
      end
    end

    # Text label or arrow callout annotation in data coordinates.
    class Annotation < Base
      attr_reader :text, :xy, :xytext, :color, :size, :weight, :arrow, :arrow_color

      def initialize(text, xy:, xytext: nil, color: nil, size: 11.0,
                     weight: 500, ha: :left, va: :auto, arrow: false,
                     arrow_color: nil, alpha: 1.0, zorder: 5)
        super(zorder: zorder, alpha: alpha, clip_on: false)
        @text = text.to_s
        @xy = [
          Scale::DateTime.temporal?(xy[0]) ? Scale::DateTime.to_epoch(xy[0]) : xy[0].to_f,
          xy[1].to_f
        ]
        @explicit_xytext = !xytext.nil?
        @xytext = xytext ? [
          Scale::DateTime.temporal?(xytext[0]) ? Scale::DateTime.to_epoch(xytext[0]) : xytext[0].to_f,
          xytext[1].to_f
        ] : @xy
        @color = color ? Color.resolve(color) : nil
        @size = size.to_f
        @weight = weight
        @ha = ha
        @va = va
        @arrow = arrow || !xytext.nil?
        @arrow_color = arrow_color ? Color.resolve(arrow_color) : nil
      end

      def explicit_xytext?
        @explicit_xytext
      end

      def draw(renderer, transform)
        return unless @visible
        return unless transform.valid_point?(@xy[0], @xy[1])

        tx, ty = transform.data_to_px(@xytext[0], @xytext[1])
        px, py = transform.data_to_px(@xy[0], @xy[1])
        col = @color || transform.theme.text_color
        acol = @arrow_color || col

        if @arrow && ((tx - px).abs > 2 || (ty - py).abs > 2)
          renderer.draw_arrow(tx, ty, px, py, color: acol, stroke_width: 1.3, alpha: @alpha)
        end

        anchor = case @ha.to_sym
                 when :center, :middle then :middle
                 when :right, :end then :end
                 else :start
                 end
        renderer.draw_text(tx, ty - 4, @text, color: col, size: @size, weight: @weight, anchor: anchor)
      end
    end
  end
end
