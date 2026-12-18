# frozen_string_literal: true

module Rbplot
  # Small statistics layer for charts: LOESS smoothing, bootstrap confidence bands
  # and least-squares fits with diagnostics. Pure Ruby, deterministic with a seed.
  module Stats
    module_function

    # Locally weighted regression (Cleveland 1979): tricube-weighted linear fits over
    # the nearest `frac` share of points, with `iterations` robustness passes
    # (bisquare reweighting) that damp outliers. Returns [grid_x, smoothed_y].
    def loess(xs, ys, frac: 0.5, iterations: 2, grid: 80, at: nil)
      pairs = clean_pairs(xs, ys).sort_by(&:first)
      raise InvalidDataError, "LOESS needs at least 4 finite points" if pairs.length < 4

      x = pairs.map(&:first)
      y = pairs.map(&:last)
      n = x.length
      k = [(frac.to_f.clamp(0.05, 1.0) * n).ceil, 3].max
      robust = Array.new(n, 1.0)

      iterations.to_i.clamp(0, 6).times do
        fitted = x.map { |x0| local_fit(x, y, robust, x0, k) }
        resid = y.each_index.map { |i| (y[i] - fitted[i]).abs }
        s = median(resid)
        break if s < 1e-12

        robust = resid.map { |r| (u = r / (6 * s)) < 1 ? (1 - u * u)**2 : 0.0 }
      end

      lo, hi = x.minmax
      gx = if at then at.map(&:to_f)
           elsif grid.to_i < 2 then x
           else Array.new(grid) { |i| lo + (hi - lo) * i / (grid - 1).to_f }
           end
      [gx, gx.map { |x0| local_fit(x, y, robust, x0, k) }]
    end

    # Percentile bootstrap band for any smoother: resamples (x, y) pairs `n` times,
    # refits with the block (which must return y values on `grid_x`), and returns
    # [lower, upper] at the requested confidence level.
    def bootstrap_band(xs, ys, grid_x, n: 200, level: 0.95, seed: 42)
      pairs = clean_pairs(xs, ys)
      rng = Random.new(seed)
      fits = Array.new(n) do
        sample = Array.new(pairs.length) { pairs[rng.rand(pairs.length)] }
        yield(sample.map(&:first), sample.map(&:last), grid_x)
      rescue InvalidDataError
        nil
      end.compact
      raise InvalidDataError, "bootstrap produced no valid fits" if fits.empty?

      alpha = (1 - level) / 2.0
      grid_x.each_index.map do |i|
        col = fits.map { |f| f[i] }.select(&:finite?).sort
        [quantile(col, alpha), quantile(col, 1 - alpha)]
      end.transpose
    end

    # Ordinary least squares y = a + b x with standard diagnostics.
    def linear_fit(xs, ys)
      pairs = clean_pairs(xs, ys)
      n = pairs.length
      raise InvalidDataError, "linear fit needs at least 3 points" if n < 3

      mx = pairs.sum(&:first) / n
      my = pairs.sum(&:last) / n
      sxx = pairs.sum { |x, _| (x - mx)**2 }
      raise InvalidDataError, "x values are constant" if sxx < 1e-15

      sxy = pairs.sum { |x, y| (x - mx) * (y - my) }
      slope = sxy / sxx
      intercept = my - slope * mx
      residuals = pairs.map { |x, y| y - (intercept + slope * x) }
      sse = residuals.sum { |r| r * r }
      sst = pairs.sum { |_, y| (y - my)**2 }
      se_slope = Math.sqrt(sse / (n - 2) / sxx)
      t = se_slope.positive? ? slope / se_slope : Float::INFINITY
      {
        slope: slope, intercept: intercept, r_squared: sst.positive? ? 1 - sse / sst : 1.0,
        residuals: residuals, std_error: se_slope, t_stat: t, p_value: two_sided_p(t, n - 2), n: n
      }
    end

    def clean_pairs(xs, ys)
      Data.to_array(xs).zip(Data.to_array(ys)).filter_map do |x, y|
        next unless x.is_a?(Numeric) && y.is_a?(Numeric)

        xf = x.to_f
        yf = y.to_f
        [xf, yf] if xf.finite? && yf.finite?
      end
    end

    def local_fit(x, y, robust, x0, k)
      dists = x.map { |xi| (xi - x0).abs }
      h = dists.sort[k - 1]
      h = 1e-12 if h <= 0
      sw = swx = swy = swxx = swxy = 0.0
      x.each_index do |i|
        u = dists[i] / (h * 1.000001)
        next if u >= 1

        w = (1 - u**3)**3 * robust[i]
        sw += w
        swx += w * x[i]
        swy += w * y[i]
        swxx += w * x[i] * x[i]
        swxy += w * x[i] * y[i]
      end
      return Float::NAN if sw <= 0

      den = sw * swxx - swx * swx
      return swy / sw if den.abs < 1e-12

      b = (sw * swxy - swx * swy) / den
      a = (swy - b * swx) / sw
      a + b * x0
    end

    def median(values)
      quantile(values.sort, 0.5)
    end

    def quantile(sorted, q)
      return Float::NAN if sorted.empty?

      pos = q * (sorted.length - 1)
      lo = sorted[pos.floor]
      hi = sorted[pos.ceil]
      lo + (hi - lo) * (pos - pos.floor)
    end

    # Two-sided p-value of a t statistic (regularized incomplete beta via continued fraction).
    def two_sided_p(t, dof)
      return 0.0 unless t.finite?

      x = dof / (dof + t * t)
      incomplete_beta(x, dof / 2.0, 0.5)
    end

    def incomplete_beta(x, a, b)
      return 0.0 if x <= 0
      return 1.0 if x >= 1

      lbeta = Math.lgamma(a + b)[0] - Math.lgamma(a)[0] - Math.lgamma(b)[0]
      front = Math.exp(Math.log(x) * a + Math.log(1 - x) * b + lbeta)
      return front * beta_cf(x, a, b) / a if x < (a + 1) / (a + b + 2)

      1 - front * beta_cf(1 - x, b, a) / b
    end

    def beta_cf(x, a, b)
      c = 1.0
      d = 1 - (a + b) * x / (a + 1)
      d = 1e-30 if d.abs < 1e-30
      d = 1 / d
      h = d
      (1..200).each do |m|
        m2 = 2 * m
        aa = m * (b - m) * x / ((a + m2 - 1) * (a + m2))
        d = 1 + aa * d
        d = 1e-30 if d.abs < 1e-30
        c = 1 + aa / c
        c = 1e-30 if c.abs < 1e-30
        d = 1 / d
        h *= d * c
        aa = -(a + m) * (a + b + m) * x / ((a + m2) * (a + m2 + 1))
        d = 1 + aa * d
        d = 1e-30 if d.abs < 1e-30
        c = 1 + aa / c
        c = 1e-30 if c.abs < 1e-30
        d = 1 / d
        del = d * c
        h *= del
        break if (del - 1).abs < 1e-10
      end
      h
    end
  end
end
