# frozen_string_literal: true

require_relative "color"
require_relative "raster"
require_relative "scale"

module Rbplot
  # Density images for big scatters: every point is counted into the pixel it falls on,
  # the counts are summed over the marker's footprint (a box as wide as the marker) and
  # shaded, so a million points cost one pass over the data and the output size depends
  # only on the plot size. ScatterSeries switches to this above AGGREGATE_THRESHOLD.
  #
  # Shading (one 256-entry RGBA table, indexed by a per-pixel level):
  #   :log    level = log(1 + n) / log(1 + max) (default; series colour, light to deep)
  #   :stack  level = 1 - (1 - alpha)^n, what n stacked markers of opacity alpha show
  # With c: values, the colour is the colormap at the mean c of the pixel and the level
  # sets the opacity.
  #
  # rbplot-native has the same kernels in C (Native.density_bin / density_box /
  # density_shade); both give the same bytes.
  module Density
    module_function

    # [x0, kx, y0, ky, xlog, ylog]: canvas px = (tx - x0) * kx, py = (y0 - ty) * ky, with
    # tx = x on linear and date axes and log(x) / xlog on log axes (xlog = 0.0 for linear).
    # nil for other scales (the generic per-point path handles them).
    def pixel_params(transform, width, height)
      return nil unless transform.respond_to?(:axis_params)

      xl = log_kind(transform.xscale) or return nil
      yl = log_kind(transform.yscale) or return nil
      tx_min, tx_span, ty_min, ty_span = transform.axis_params
      [tx_min, width / tx_span, ty_min + ty_span, height / ty_span, xl, yl]
    end

    def log_kind(scale)
      if scale.instance_of?(Scale::Linear) || scale.instance_of?(Scale::DateTime) then 0.0
      elsif scale.instance_of?(Scale::Log) then scale.log_base.to_f
      end
    end

    # Counts per pixel ([counts, csum, ccount], Arrays of w * h; csum and ccount only with
    # cvals: sum and number of finite c values). nil when a value is not a number.
    def bin(xs, ys, params, w, h, cvals = nil)
      x0, kx, y0, ky, xl, yl = params
      n = xs.length < ys.length ? xs.length : ys.length
      counts = Array.new(w * h, 0)
      csum = cvals ? Array.new(w * h, 0.0) : nil
      ccount = cvals ? Array.new(w * h, 0) : nil
      wf = w.to_f
      hf = h.to_f
      w1 = w - 1
      h1 = h - 1
      i = 0
      if xl.zero? && yl.zero? && cvals.nil?
        # The common case, kept as tight as Ruby allows.
        while i < n
          px = (xs[i] - x0) * kx
          if px >= 0.0 && px <= wf
            py = (y0 - ys[i]) * ky
            if py >= 0.0 && py <= hf
              ix = px.to_i
              ix = w1 if ix > w1
              iy = py.to_i
              iy = h1 if iy > h1
              counts[iy * w + ix] += 1
            end
          end
          i += 1
        end
        return [counts, nil, nil]
      end

      nan = Float::NAN
      while i < n
        x = xs[i]
        y = ys[i]
        x = x > 0 ? Math.log(x) / xl : nan unless xl.zero?
        y = y > 0 ? Math.log(y) / yl : nan unless yl.zero?
        px = (x - x0) * kx
        py = (y0 - y) * ky
        if px >= 0.0 && px <= wf && py >= 0.0 && py <= hf
          ix = px.to_i
          ix = w1 if ix > w1
          iy = py.to_i
          iy = h1 if iy > h1
          k = iy * w + ix
          counts[k] += 1
          if cvals
            c = cvals[i]
            if c.is_a?(Float) && c.finite?
              csum[k] += c
              ccount[k] += 1
            end
          end
        end
        i += 1
      end
      [counts, csum, ccount]
    rescue NoMethodError, TypeError, ArgumentError, Math::DomainError
      nil
    end

    # Binning through the axes' own transform, for scales without a closed form here and
    # for values that are not plain numbers. Same output layout as #bin.
    def bin_generic(xs, ys, transform, box, s, w, h, cvals = nil)
      counts = Array.new(w * h, 0)
      csum = cvals ? Array.new(w * h, 0.0) : nil
      ccount = cvals ? Array.new(w * h, 0) : nil
      n = [xs.length, ys.length].min
      n.times do |i|
        xv = xs[i]
        yv = ys[i]
        next unless transform.valid_point?(xv, yv)

        px, py = transform.data_to_px(xv, yv)
        px = (px - box[:x]) * s
        py = (py - box[:y]) * s
        next unless px >= 0.0 && px <= w && py >= 0.0 && py <= h

        k = [py.to_i, h - 1].min * w + [px.to_i, w - 1].min
        counts[k] += 1
        c = cvals && cvals[i]
        next unless c.is_a?(Float) && c.finite?

        csum[k] += c
        ccount[k] += 1
      end
      [counts, csum, ccount]
    end

    # Sum over a (2r + 1)-pixel square around each pixel (clipped at the edges): the
    # number of r-radius markers covering it. Two running-sum passes, O(w * h).
    def box_sum(grid, w, h, r)
      return grid if r <= 0

      zero = grid.first.is_a?(Float) ? 0.0 : 0
      tmp = Array.new(w * h, zero)
      y = 0
      while y < h
        row = y * w
        sum = zero
        x = 0
        lim = r < w - 1 ? r : w - 1
        while x <= lim
          sum += grid[row + x]
          x += 1
        end
        x = 0
        while x < w
          tmp[row + x] = sum
          add = x + r + 1
          sum += grid[row + add] if add < w
          sub = x - r
          sum -= grid[row + sub] if sub >= 0
          x += 1
        end
        y += 1
      end
      out = Array.new(w * h, zero)
      x = 0
      while x < w
        sum = zero
        y = 0
        lim = r < h - 1 ? r : h - 1
        while y <= lim
          sum += tmp[y * w + x]
          y += 1
        end
        y = 0
        while y < h
          out[y * w + x] = sum
          add = y + r + 1
          sum += tmp[add * w + x] if add < h
          sub = y - r
          sum -= tmp[sub * w + x] if sub >= 0
          y += 1
        end
        x += 1
      end
      out
    end

    # Straight RGBA bytes for the counts. lut: 256 RGBA entries (1024 bytes) indexed by
    # level; with clut (256 RGB entries) the colour comes from the mean c instead and the
    # lut only gives the alpha.
    def shade(counts, lut, how: :log, stack_alpha: 0.1, csum: nil, ccount: nil, clut: nil, vmin: 0.0, span: 1.0)
      max = counts.max || 0
      clear = "\0\0\0\0".b
      return [clear * counts.length, 0] if max.zero?

      logmax = Math.log(1.0 + max)
      keep = 1.0 - stack_alpha
      cache = {}
      level = lambda do |c|
        v = how == :stack ? 1.0 - keep**c : Math.log(1.0 + c) / logmax
        (v * 255).round.clamp(0, 255)
      end
      pixels = if clut
                 counts.each_with_index.map do |c, k|
                   next clear if c.zero?

                   jc = 0
                   if ccount[k].positive?
                     t = ((csum[k] / ccount[k] - vmin) / span).clamp(0.0, 1.0)
                     jc = (t * 255).round.clamp(0, 255)
                   end
                   jd = (cache[c] ||= level.call(c))
                   clut.byteslice(jc * 3, 3) + lut.byteslice(jd * 4 + 3, 1)
                 end
               else
                 counts.map do |c|
                   c.zero? ? clear : (cache[c] ||= lut.byteslice(level.call(c) * 4, 4))
                 end
               end
      [pixels.join, max]
    end

    # 256-entry RGBA table for a single-colour density: light and translucent where few
    # points fall, the full series colour (deepened a little) where most do.
    def ramp_lut(hex, opacity: 1.0)
      r, g, b = Color.hex_to_rgb(Color.resolve(hex))
      Array.new(256) do |j|
        t = j / 255.0
        deepen = 1.0 - 0.32 * t * t
        a = (0.28 + 0.72 * t) * opacity
        [(r * deepen).round, (g * deepen).round, (b * deepen).round, (a * 255).round.clamp(0, 255)].pack("C4")
      end.join
    end

    # Series colour with alpha = level (for how: :stack).
    def stack_lut(hex)
      r, g, b = Color.hex_to_rgb(Color.resolve(hex))
      Array.new(256) { |j| [r, g, b, j].pack("C4") }.join
    end

    # Colormap from its low-but-visible end (as datashade) at full opacity.
    def cmap_lut(cmap, opacity: 1.0)
      a = (255 * opacity).round.clamp(0, 255)
      Array.new(256) do |j|
        r, g, b = Color.hex_to_rgb(Color.colormap(cmap, 0.12 + 0.88 * j / 255.0))
        [r, g, b, a].pack("C4")
      end.join
    end

    # 256 RGB entries of a colormap over 0..1 (colour by mean c).
    def value_clut(cmap)
      Array.new(256) do |j|
        Color.hex_to_rgb(Color.colormap(cmap, j / 255.0)).pack("C3")
      end.join
    end

    # Renders points to a density image. opts: lut:, how:, stack_alpha:, radius: (pixels),
    # cvals:, clut:, vmin:, span:. Returns [Raster::Image, max_count, drawn_points].
    def render(xs, ys, transform, box, s, opts)
      w = (box[:width] * s).ceil
      h = (box[:height] * s).ceil
      w = 1 if w < 1
      h = 1 if h < 1
      params = pixel_params(transform, box[:width] * s, box[:height] * s)
      cvals = opts[:cvals]
      native = params && Native.enabled? && render_native(xs, ys, params, w, h, opts)
      return [Raster::Image.new(w, h, native[0]), native[1], nil] if native

      binned = params && bin(xs, ys, params, w, h, cvals)
      binned ||= bin_generic(xs, ys, transform, box, s, w, h, cvals)
      counts, csum, ccount = binned
      r = opts[:radius].to_i
      counts = box_sum(counts, w, h, r)
      if cvals
        csum = box_sum(csum, w, h, r)
        ccount = box_sum(ccount, w, h, r)
      end
      rgba, max = shade(counts, opts[:lut], how: opts[:how] || :log, stack_alpha: opts[:stack_alpha] || 0.1,
                                            csum: csum, ccount: ccount, clut: opts[:clut],
                                            vmin: opts[:vmin] || 0.0, span: opts[:span] || 1.0)
      [Raster::Image.new(w, h, rgba), max, nil]
    end

    def render_native(xs, ys, params, w, h, opts)
      return nil unless Native.respond_to?(:density_bin)

      cvals = opts[:cvals]
      binned = Native.density_bin(xs, ys, cvals, w, h, params) or return nil
      counts, csum, ccount = binned
      r = opts[:radius].to_i
      if r.positive?
        counts = Native.density_box(counts, w, h, r, false)
        if cvals
          csum = Native.density_box(csum, w, h, r, true)
          ccount = Native.density_box(ccount, w, h, r, false)
        end
      end
      Native.density_shade(counts, opts[:lut], (opts[:how] || :log).to_s, (opts[:stack_alpha] || 0.1).to_f,
                           csum, ccount, opts[:clut], (opts[:vmin] || 0.0).to_f, (opts[:span] || 1.0).to_f)
    end
  end
end
