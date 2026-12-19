# frozen_string_literal: true

require_relative "base"
require_relative "../raster"
require_relative "../color"

module Rbplot
  module Artist
    # Datashader-style aggregation: every point (or line segment) is counted into a
    # pixel grid at the output resolution, then counts are shaded through a colormap.
    # Cost is linear in the data and the output size stays constant, so millions of
    # points or thousands of overlapping series render as one honest density image.
    class DatashadeSeries < Base
      attr_reader :x, :y, :cmap, :how, :kind, :counts_max

      HOWS = %i[log linear eq_hist].freeze

      def initialize(x, y, kind: :points, how: :log, cmap: :viridis, spread: 0, label: nil, zorder: 2, alpha: 1.0,
                     sql: nil, source: nil)
        super(zorder: zorder, alpha: alpha, label: label)
        @sql = sql # { relation:, x:, y: }: counts come from a GROUP BY at draw time
        # Any object with datashade_bounds and datashade_counts(xlim:, ylim:, width:, height:)
        # (Rbplot::Sources): counts come from the store at the plot's pixel size.
        @source = source
        lazy = sql || source
        @x = lazy ? [] : Data.to_array(x).map { |v| v.nil? ? Float::NAN : v.to_f }
        @y = lazy ? [] : Data.to_array(y).map { |v| v.nil? ? Float::NAN : v.to_f }
        raise InvalidDataError, "datashade needs x and y of equal length" unless @x.length == @y.length
        raise InvalidStyleError, "how must be one of #{HOWS.join(', ')}" unless HOWS.include?(how.to_sym)

        @kind = kind.to_sym
        @how = how.to_sym
        @cmap = cmap.to_sym
        @spread = spread.to_i.clamp(0, 3)
        @counts_max = 0
      end

      def data_bounds
        @data_bounds ||= compute_bounds
      end

      def compute_bounds
        return @source.datashade_bounds if @source

        xmin, xmax = @sql ? SQL.minmax(@sql[:relation], @sql[:x]) : Data.finite_minmax(@x)
        ymin, ymax = @sql ? SQL.minmax(@sql[:relation], @sql[:y]) : Data.finite_minmax(@y)
        return nil if xmin.nil? || ymin.nil?

        { xmin: xmin, xmax: xmax, ymin: ymin, ymax: ymax }
      end

      def legend_entries
        []
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        s = renderer.supports_images? ? renderer.raster_scale.to_f : 1.0
        w = (box[:width] * s).ceil
        h = (box[:height] * s).ceil
        return if !@sql && !@source && draw_native(renderer, transform, box, s, w, h)

        if @sql || @source
          raise InvalidStyleError, "datashade from a database needs linear axes" unless transform.linear_params

          xlim = transform.xlim.minmax
          ylim = transform.ylim.minmax
          counts = if @sql
                     SQL.bin2d(@sql[:relation], @sql[:x], @sql[:y], xlim: xlim, ylim: ylim, width: w, height: h)
                   else
                     Array(@source.datashade_counts(xlim: xlim, ylim: ylim, width: w, height: h)).map(&:to_i)
                   end
          raise InvalidDataError, "datashade source returned #{counts.length} counts for #{w}x#{h}" unless counts.length == w * h
        else
          counts = Array.new(w * h, 0)
          aggregate(counts, w, h, s, box, transform)
        end
        spread!(counts, w, h) if @spread.positive?
        image = shade(counts, w, h)

        if renderer.supports_images?
          renderer.draw_image(box[:x], box[:y], w / s, h / s, image)
        else
          draw_cells(renderer, counts, w, h, box)
        end
      end

      private

      # rbplot-native: binning, spreading and shading in C (same results as below).
      def draw_native(renderer, transform, box, s, w, h)
        return false unless Native.enabled? && renderer.supports_images?

        lp = transform.linear_params or return false
        packed = Native.datashade_counts(@x, @y, @kind == :line, w, h, s,
                                         [box[:x].to_f, box[:y].to_f, box[:width].to_f, box[:height].to_f], lp)
        return false unless packed

        packed = Native.datashade_spread(packed, w, h, @spread) if @spread.positive?
        @counts_max = Native.datashade_max(packed)
        rgba = if @counts_max.zero?
                 [0, 0, 0, 0].pack("C4") * (w * h)
               else
                 Native.datashade_shade(packed, @how.to_s, shade_lut)
               end
        renderer.draw_image(box[:x], box[:y], w / s, h / s, Raster::Image.new(w, h, rgba))
        true
      end

      def shade_lut
        Array.new(256) do |i|
          r, g, b = Color.hex_to_rgb(Color.colormap(@cmap, 0.12 + 0.88 * i / 255.0))
          [r, g, b, (255 * @alpha).round].pack("C4")
        end.join
      end

      def aggregate(counts, w, h, s, box, transform)
        px_points = @x.each_index.map do |i|
          next nil unless transform.valid_point?(@x[i], @y[i])

          px, py = transform.data_to_px(@x[i], @y[i])
          [(px - box[:x]) * s, (py - box[:y]) * s]
        end

        if @kind == :line
          px_points.each_cons(2) do |a, b|
            next if a.nil? || b.nil?

            rasterize_segment(counts, w, h, a, b)
          end
        else
          px_points.each do |pt|
            next unless pt

            cx = pt[0].floor
            cy = pt[1].floor
            counts[cy * w + cx] += 1 if cx >= 0 && cy >= 0 && cx < w && cy < h
          end
        end
      end

      # DDA line rasterization: one count per pixel the segment passes through.
      def rasterize_segment(counts, w, h, a, b)
        dx = b[0] - a[0]
        dy = b[1] - a[1]
        steps = [dx.abs, dy.abs].max.ceil
        steps = 1 if steps.zero?
        return if steps > 20_000

        sx = dx / steps
        sy = dy / steps
        x = a[0]
        y = a[1]
        last = nil
        (steps + 1).times do
          cx = x.floor
          cy = y.floor
          idx = cy * w + cx
          if cx >= 0 && cy >= 0 && cx < w && cy < h && idx != last
            counts[idx] += 1
            last = idx
          end
          x += sx
          y += sy
        end
      end

      def spread!(counts, w, h)
        src = counts.dup
        r = @spread
        h.times do |y|
          w.times do |x|
            c = src[y * w + x]
            next if c.zero?

            ((y - r)..(y + r)).each do |yy|
              next if yy.negative? || yy >= h

              ((x - r)..(x + r)).each do |xx|
                next if xx.negative? || xx >= w || (xx == x && yy == y)

                counts[yy * w + xx] = [counts[yy * w + xx], c].max
              end
            end
          end
        end
      end

      def shade(counts, w, h)
        @counts_max = counts.max || 0
        rgba = String.new(capacity: w * h * 4, encoding: Encoding::BINARY)
        clear = [0, 0, 0, 0].pack("C4")
        return Raster::Image.new(w, h, clear * (w * h)) if @counts_max.zero?

        norm = normalizer(counts)
        lut = shade_lut
        counts.each do |c|
          rgba << (c.zero? ? clear : lut.byteslice(4 * (norm.call(c) * 255).round.clamp(0, 255), 4))
        end
        Raster::Image.new(w, h, rgba)
      end

      def normalizer(counts)
        max = @counts_max.to_f
        case @how
        when :linear then ->(c) { c / max }
        when :log then ->(c) { Math.log(1.0 + c) / Math.log(1.0 + max) }
        else
          # Histogram equalization over non-empty pixels: equal colour area per count rank.
          nonzero = counts.reject(&:zero?).sort
          ranks = {}
          nonzero.each_with_index { |c, i| ranks[c] = i }
          n = [nonzero.length - 1, 1].max.to_f
          ->(c) { ranks.fetch(c, 0) / n }
        end
      end

      # Backends without image support (terminal): draw coarse cells instead.
      def draw_cells(renderer, counts, w, h, box)
        norm = normalizer(counts)
        step = [[w, h].max / 60, 1].max
        (0...h).step(step) do |y|
          (0...w).step(step) do |x|
            c = counts[y * w + x]
            next if c.zero?

            renderer.draw_rect(box[:x] + x, box[:y] + y, step, step,
                               fill: Color.colormap(@cmap, 0.12 + 0.88 * norm.call(c)), alpha: @alpha)
          end
        end
      end
    end
  end
end
