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

    # ------------------------------------------------------------------ distributions

    # Inverse standard normal CDF (Acklam's rational approximation, |error| < 1.2e-9).
    def norm_ppf(p)
      raise InvalidDataError, "probability must be in (0, 1)" unless p.positive? && p < 1

      a = [-3.969683028665376e+01, 2.209460984245205e+02, -2.759285104469687e+02, 1.383577518672690e+02, -3.066479806614716e+01, 2.506628277459239e+00]
      b = [-5.447609879822406e+01, 1.615858368580409e+02, -1.556989798598866e+02, 6.680131188771972e+01, -1.328068155288572e+01]
      c = [-7.784894002430293e-03, -3.223964580411365e-01, -2.400758277161838e+00, -2.549732539343734e+00, 4.374664141464968e+00, 2.938163982698783e+00]
      d = [7.784695709041462e-03, 3.224671290700398e-01, 2.445134137142996e+00, 3.754408661907416e+00]
      if p < 0.02425
        q = Math.sqrt(-2 * Math.log(p))
        (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1)
      elsif p > 1 - 0.02425
        -norm_ppf(1 - p)
      else
        q = p - 0.5
        r = q * q
        (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q /
          (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1)
      end
    end

    # Theoretical normal quantiles (Blom plotting positions) against the sorted sample.
    def qq(values)
      ys = values.map(&:to_f).select(&:finite?).sort
      n = ys.length
      raise InvalidDataError, "Q-Q plot needs at least 3 values" if n < 3

      xs = (1..n).map { |i| norm_ppf((i - 0.375) / (n + 0.25)) }
      [xs, ys]
    end

    # ------------------------------------------------------------------ survival

    # Kaplan-Meier survival curve with Greenwood variance and log-log confidence limits.
    # Returns [{ time:, survival:, lower:, upper:, at_risk:, events:, censored: }], starting
    # at time 0 with survival 1.
    def kaplan_meier(durations, events, level: 0.95)
      pairs = durations.map(&:to_f).zip(events.map { |e| e == true || e.to_s == "1" || e == 1 })
      raise InvalidDataError, "kaplan_meier needs durations and events of equal length" unless durations.length == events.length

      z = norm_ppf(0.5 + level / 2.0)
      at_risk = pairs.length
      s = 1.0
      var_sum = 0.0
      out = [{ time: 0.0, survival: 1.0, lower: 1.0, upper: 1.0, at_risk: at_risk, events: 0, censored: 0 }]
      pairs.group_by(&:first).sort.each do |t, group|
        d = group.count(&:last)
        c = group.length - d
        if d.positive?
          s *= (1.0 - d.to_f / at_risk)
          var_sum += d.to_f / (at_risk * (at_risk - d)) if at_risk > d
        end
        lo, hi = loglog_band(s, var_sum, z)
        out << { time: t, survival: s, lower: lo, upper: hi, at_risk: at_risk, events: d, censored: c }
        at_risk -= group.length
      end
      out
    end

    def loglog_band(s, var_sum, z)
      return [s, s] if s <= 0 || s >= 1 || var_sum.zero?

      se = Math.sqrt(var_sum) / Math.log(s).abs
      [s**Math.exp(z * se), s**Math.exp(-z * se)]
    end

    # ------------------------------------------------------------------ meta-analysis

    # Inverse-variance fixed-effect pooled estimate from [estimate, standard_error] pairs.
    def pooled(estimates, ses, level: 0.95)
      w = ses.map { |se| 1.0 / (se.to_f**2) }
      est = estimates.each_with_index.sum { |e, i| e.to_f * w[i] } / w.sum
      se = Math.sqrt(1.0 / w.sum)
      z = norm_ppf(0.5 + level / 2.0)
      { estimate: est, lower: est - z * se, upper: est + z * se, weights: w.map { |x| x / w.sum } }
    end

    # ------------------------------------------------------------------ forecasting

    # Additive Holt-Winters (level, trend, optional season). Parameters are fitted by a
    # coarse grid search on one-step-ahead squared error unless given. Returns
    # { forecast:, lower:, upper:, fitted:, alpha:, beta:, gamma:, season:, sigma: }.
    def holt_winters(values, horizon: 12, season: :auto, alpha: nil, beta: nil, gamma: nil, level: 0.95)
      y = values.map(&:to_f)
      raise InvalidDataError, "forecast needs at least 6 finite values" if y.length < 6 || y.any? { |v| !v.finite? }

      m = season == :auto ? detect_season(y) : season&.to_i
      m = nil if m && (m < 2 || y.length < 2 * m)
      grid = [0.05, 0.15, 0.3, 0.5, 0.7, 0.9]
      best = nil
      (alpha ? [alpha] : grid).each do |a|
        (beta ? [beta] : [0.0, 0.05, 0.15, 0.3]).each do |b|
          (m ? (gamma ? [gamma] : [0.05, 0.2, 0.4]) : [0.0]).each do |g|
            fit = hw_run(y, a, b, g, m)
            best = fit.merge(alpha: a, beta: b, gamma: g) if best.nil? || fit[:sse] < best[:sse]
          end
        end
      end
      n_err = [y.length - (m || 1) - 1, 1].max
      sigma = Math.sqrt(best[:sse] / n_err)
      z = norm_ppf(0.5 + level / 2.0)
      lvl, trend, seas = best[:state]
      forecast = (1..horizon).map { |h| lvl + h * trend + (m ? seas[(y.length + h - 1) % m] : 0.0) }
      spread = (1..horizon).map { |h| z * sigma * Math.sqrt(1 + (h - 1) * best[:alpha]**2 * (1 + h * best[:beta])**2 / [h, 1].max) }
      { forecast: forecast, lower: forecast.zip(spread).map { |f, s| f - s }, upper: forecast.zip(spread).map { |f, s| f + s },
        fitted: best[:fitted], alpha: best[:alpha], beta: best[:beta], gamma: best[:gamma], season: m, sigma: sigma }
    end

    def hw_run(y, a, b, g, m)
      if m
        first = y.first(m)
        lvl = first.sum / m
        trend = y.length >= 2 * m ? (y[m, m].sum - first.sum) / (m * m).to_f : 0.0
        seas = first.map { |v| v - lvl }
      else
        lvl = y[0]
        trend = y[1] - y[0]
        seas = nil
      end
      sse = 0.0
      fitted = []
      start = m || 1
      y.each_with_index do |v, t|
        s_t = m ? seas[t % m] : 0.0
        pred = lvl + trend + s_t
        fitted << (t < start ? v : pred)
        next if t < start

        sse += (v - pred)**2
        prev = lvl
        lvl = a * (v - s_t) + (1 - a) * (lvl + trend)
        trend = b * (lvl - prev) + (1 - b) * trend
        seas[t % m] = g * (v - lvl) + (1 - g) * s_t if m
      end
      { sse: sse, fitted: fitted, state: [lvl, trend, seas] }
    end

    # The candidate period (7, 12, 24, 52, 4) with the strongest autocorrelation above 0.3.
    def detect_season(y)
      mean = y.sum / y.length
      denom = y.sum { |v| (v - mean)**2 }
      return nil if denom.zero?

      diffs = y.each_cons(2).map { |a, b| b - a } # remove trend before looking for cycles
      dm = diffs.sum / diffs.length
      dd = diffs.sum { |v| (v - dm)**2 }
      return nil if dd.zero?

      scored = [4, 7, 12, 24, 52].select { |p| diffs.length > 2 * p }.map do |p|
        r = (0...(diffs.length - p)).sum { |i| (diffs[i] - dm) * (diffs[i + p] - dm) } / dd
        [r, p]
      end
      r, p = scored.max
      r && r > 0.3 ? p : nil
    end

    # Indices of anomalies: each point against a line fitted through its neighbours
    # (so trends and edges are fine), scaled by the neighbours' median absolute deviation.
    def anomalies(values, window: 24, threshold: 3.5)
      y = values.map(&:to_f)
      half = [window.to_i / 2, 2].max
      y.each_index.select do |i|
        lo = [i - half, 0].max
        hi = [i + half, y.length - 1].min
        js = (lo..hi).reject { |j| j == i || !y[j].finite? }
        next false if js.length < 4 || !y[i].finite?

        n = js.length.to_f
        mx = js.sum / n
        my = js.sum { |j| y[j] } / n
        sxx = js.sum { |j| (j - mx)**2 }
        slope = sxx.zero? ? 0.0 : js.sum { |j| (j - mx) * (y[j] - my) } / sxx
        resid = js.map { |j| y[j] - (my + slope * (j - mx)) }
        mad = quantile(resid.map(&:abs).sort, 0.5)
        scale = mad.zero? ? resid.sum(&:abs) / n : 1.4826 * mad
        # A perfectly smooth neighbourhood has no spread: compare against a tiny share of the range.
        floor = 1e-6 * ((y.select(&:finite?).max || 0) - (y.select(&:finite?).min || 0)).abs
        scale = [scale, floor, 1e-12].max
        (y[i] - (my + slope * (i - mx))).abs / scale > threshold
      end
    end
  end
end
