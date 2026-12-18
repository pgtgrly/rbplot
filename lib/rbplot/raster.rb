# frozen_string_literal: true

require "zlib"
require_relative "color"

module Rbplot
  # Shared pure-Ruby raster utilities: an 8-bit RGBA PNG encoder and a fast
  # anti-aliased point-splatting canvas used to rasterize dense marker layers
  # (Matplotlib's `rasterized=True`, chosen automatically above a point count).
  module Raster
    PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b

    module_function

    # Encodes a packed RGBA byte string as an 8-bit RGBA PNG.
    def encode_png(width, height, rgba)
      stride = width * 4
      raw = String.new(capacity: height * (stride + 1), encoding: Encoding::BINARY)
      height.times { |row| raw << "\x00".b << rgba.byteslice(row * stride, stride) }
      ihdr = [width, height, 8, 6, 0, 0, 0].pack("N2C5")
      PNG_SIGNATURE + png_chunk("IHDR", ihdr) +
        png_chunk("IDAT", Zlib::Deflate.deflate(raw, Zlib::DEFAULT_COMPRESSION)) +
        png_chunk("IEND", "".b)
    end

    def png_chunk(type, data)
      body = type.b + data.b
      [data.bytesize].pack("N") + body + [Zlib.crc32(body)].pack("N")
    end

    # Class used to rasterize dense layers. An optional native extension can swap in a
    # faster implementation with the same interface (new(w, h, mono:), #stamp, #to_rgba,
    # #to_png, #width, #height).
    class << self
      attr_writer :canvas_class

      def canvas_class
        return @canvas_class if @canvas_class

        Native.enabled? && defined?(Native::Canvas) ? Native::Canvas : Canvas
      end
    end

    # A finished RGBA image (straight alpha) with the same interface backends expect
    # from a Canvas: #width, #height, #to_rgba, #to_png.
    class Image
      attr_reader :width, :height

      def initialize(width, height, rgba)
        @width = width
        @height = height
        @rgba = rgba
      end

      def to_rgba
        @rgba
      end

      def to_png
        @to_png ||= Raster.encode_png(@width, @height, @rgba)
      end
    end

    # Accumulates anti-aliased round or square marks into a premultiplied RGBA
    # float buffer, compositing source-over. Coverage kernels are cached per
    # (radius, sub-pixel offset), so each mark costs only its pixel footprint.
    class Canvas
      SUBPIXEL = 4

      attr_reader :width, :height

      # With `mono: [r, g, b]` every mark shares one colour. Overlap then reduces to
      # alpha = 1 - prod(1 - a_i), accumulated as a sum of logs: one add per pixel.
      def initialize(width, height, mono: nil)
        @width = [width.to_i, 1].max
        @height = [height.to_i, 1].max
        n = @width * @height
        @mono = mono
        if mono
          @acc = Array.new(n, 0.0)
        else
          @r = Array.new(n, 0.0)
          @g = Array.new(n, 0.0)
          @b = Array.new(n, 0.0)
          @a = Array.new(n, 0.0)
        end
        @kernels = {}
        @log_kernels = {}
      end

      # Stamps a mark centred at (cx, cy) in canvas pixels. `rgb` is [r, g, b] 0..255
      # (ignored in mono mode).
      def stamp(cx, cy, radius, rgb, alpha, shape: :disc)
        return unless cx.finite? && cy.finite?

        ix = cx.floor
        iy = cy.floor
        fx = ((cx - ix) * SUBPIXEL).floor
        fy = ((cy - iy) * SUBPIXEL).floor
        rq = (radius * SUBPIXEL).round
        key = [shape, rq, fx, fy]
        kernel = (@kernels[key] ||= build_kernel(shape, rq.to_f / SUBPIXEL, fx, fy))
        w = @width
        h = @height
        reach = kernel.first ? kernel.first[3] : 0
        inside = ix - reach >= 0 && iy - reach >= 0 && ix + reach < w && iy + reach < h

        if @mono
          lk = (@log_kernels[[key, alpha]] ||= kernel.map do |dx, dy, cov, _|
            [dx, dy, dy * w + dx, Math.log(1.0 - [alpha * cov, 0.999999].min)]
          end)
          base = iy * w + ix
          acc = @acc
          if inside
            lk.each { |_, _, off, l| acc[base + off] += l }
          else
            lk.each do |dx, dy, off, l|
              x = ix + dx
              y = iy + dy
              next if x.negative? || y.negative? || x >= w || y >= h

              acc[base + off] += l
            end
          end
          return
        end

        sr = rgb[0] / 255.0
        sg = rgb[1] / 255.0
        sb = rgb[2] / 255.0
        kernel.each do |dx, dy, cov, _|
          x = ix + dx
          y = iy + dy
          next if x.negative? || y.negative? || x >= w || y >= h

          a = alpha * cov
          i = y * w + x
          keep = 1.0 - a
          @r[i] = sr * a + @r[i] * keep
          @g[i] = sg * a + @g[i] * keep
          @b[i] = sb * a + @b[i] * keep
          @a[i] = a + @a[i] * keep
        end
      end

      # Straight (non-premultiplied) RGBA bytes.
      def to_rgba
        return mono_rgba if @mono

        out = Array.new(@width * @height * 4, 0)
        j = 0
        @a.each_with_index do |a, i|
          if a > 1e-6
            out[j] = (@r[i] / a * 255.0).round.clamp(0, 255)
            out[j + 1] = (@g[i] / a * 255.0).round.clamp(0, 255)
            out[j + 2] = (@b[i] / a * 255.0).round.clamp(0, 255)
            out[j + 3] = (a * 255.0).round.clamp(0, 255)
          end
          j += 4
        end
        out.pack("C*")
      end

      def to_png
        @to_png ||= Raster.encode_png(@width, @height, to_rgba)
      end

      private

      def mono_rgba
        r, g, b = @mono
        clear = [0, 0, 0, 0].pack("C4")
        lut = Array.new(256) { |a| [r, g, b, a].pack("C4") }
        out = String.new(capacity: @acc.size * 4, encoding: Encoding::BINARY)
        @acc.each do |l|
          if l > -0.002
            out << clear
          else
            out << lut[((1.0 - Math.exp(l)) * 255.0).round.clamp(0, 255)]
          end
        end
        out
      end

      # Pixel offsets and coverage for a mark whose centre sits at sub-pixel
      # position (fx, fy) / SUBPIXEL inside pixel (0, 0). 4x4 supersampling.
      def build_kernel(shape, radius, fx, fy)
        radius = [radius, 0.5].max
        cx = (fx + 0.5) / SUBPIXEL
        cy = (fy + 0.5) / SUBPIXEL
        reach = radius.ceil + 1
        samples = [0.125, 0.375, 0.625, 0.875]
        r2 = radius * radius
        cells = []
        (-reach..reach).each do |dy|
          (-reach..reach).each do |dx|
            hits = 0
            samples.each do |sy|
              py = dy + sy - cy
              samples.each do |sx|
                px = dx + sx - cx
                inside = shape == :square ? (px.abs <= radius && py.abs <= radius) : (px * px + py * py <= r2)
                hits += 1 if inside
              end
            end
            cells << [dx, dy, hits / 16.0, reach] if hits.positive?
          end
        end
        cells
      end
    end
  end
end
