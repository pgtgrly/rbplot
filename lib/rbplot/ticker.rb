# frozen_string_literal: true

require "time"
require_relative "config"
require_relative "number_format"
require_relative "time_zones"

module Rbplot
  # Nice-number tick placement (Heckbert / Wilkinson) and clean label formatting.
  module Ticker
    module_function

    # Step multipliers ranked by simplicity (Talbot, Lin & Hanrahan 2010, "An Extension of
    # Wilkinson's Algorithm for Positioning Tick Labels on Axes").
    NICE_Q = [1.0, 5.0, 2.0, 2.5, 4.0, 3.0].freeze
    # Weights for simplicity, coverage, density, legibility.
    TICK_WEIGHTS = [0.25, 0.2, 0.5, 0.05].freeze

    # Computes human-friendly tick values that lie inside [dmin, dmax].
    #
    # Uses the extended Wilkinson search, constrained so every tick falls within the
    # (already padded) axis limits. Typically yields `target_count` +/- 1 ticks on
    # steps of 1, 2, 2.5 or 5 x 10^n, anchored on zero when zero is in range.
    def linear_ticks(dmin, dmax, target_count: 6)
      dmin = dmin.to_f
      dmax = dmax.to_f
      return [0.0] unless dmin.finite? && dmax.finite?

      dmin, dmax = dmax, dmin if dmin > dmax

      if (dmax - dmin) <= [dmin.abs, dmax.abs].max * 1e-12
        delta = dmin.zero? ? 1.0 : (dmin.abs * 0.2)
        dmin -= delta
        dmax += delta
      end

      m = [target_count.to_i, 2].max
      # Ranges near Float::MAX overflow (dmax - dmin); tick a scaled-down copy instead.
      unless (dmax - dmin).finite?
        return linear_ticks(dmin / 4.0, dmax / 4.0, target_count: m).map { |t| t * 4.0 }
      end

      # The search squares ranges; keep magnitudes moderate so nothing overflows or underflows.
      range = dmax - dmin
      if range > 1e30 || range < 1e-30
        p = 10.0**Math.log10(range).floor
        scaled = linear_ticks(dmin / p, dmax / p, target_count: m)
        step = scaled.size > 1 ? (scaled[1] - scaled[0]) * p : p
        digits = 2 - Math.log10(step).floor
        return scaled.map { |t| digits.between?(1, 320) ? (t * p).round(digits) : t * p }
      end

      ticks = extended_ticks(dmin, dmax, m)
      ticks = heckbert_ticks(dmin, dmax, m) if ticks.nil? || ticks.size < 2
      ticks = [dmin, dmax] if ticks.empty?
      # Float noise at zero (5.6e-17 for a 0.1 step) is snapped here, relative to the step,
      # so format_number can print genuinely tiny values (1e-13) instead of "0".
      step = ticks.length > 1 ? (ticks[1] - ticks[0]).abs : 0.0
      step.positive? ? ticks.map { |t| t.abs < step * 1e-9 ? 0.0 : t } : ticks
    end

    # Extended Wilkinson search returning ticks strictly within [dmin, dmax], or nil.
    def extended_ticks(dmin, dmax, m)
      w = TICK_WEIGHTS
      n = NICE_Q.size
      range = dmax - dmin
      eps = range * 1e-9
      best_score = -2.0
      best = nil

      j = 1
      while j <= 12
        stop_j = false
        NICE_Q.each_with_index do |q, idx|
          i = idx + 1
          # Only allow steps readers can count in: 1, 2, 2.5 or 5 x 10^n (as Matplotlib's
          # MaxNLocator does). Skipped labels (j > 1) must still land on such a step.
          next unless readable_step?(j * q)

          sm = simplicity_max(i, n, j)
          if w[0] * sm + w[1] + w[2] + w[3] < best_score
            stop_j = true
            break
          end

          k = 2
          while k <= m * 4 + 2
            dm = density_max(k, m)
            break if w[0] * sm + w[1] + w[2] * dm + w[3] < best_score

            delta = range / (k + 1) / j / q
            z = Math.log10(delta).ceil
            z_guard = 0
            while z_guard < 8
              z_guard += 1
              step = j * q * (10.0**z)
              cm = coverage_max(dmin, dmax, step * (k - 1))
              break if w[0] * sm + w[1] * cm + w[2] * dm + w[3] < best_score

              # Inside-only: lmin >= dmin and lmax <= dmax.
              min_start = (dmin / step * j).ceil
              max_start = ((dmax - step * (k - 1)) / step * j).floor
              if min_start > max_start
                z += 1
                next
              end

              (min_start..max_start).each do |start|
                lmin = start * (step / j)
                lmax = lmin + step * (k - 1)
                next if lmin < dmin - eps || lmax > dmax + eps

                s = simplicity(i, n, j, lmin, lmax, step)
                c = coverage(dmin, dmax, lmin, lmax)
                g = density(k, m, dmin, dmax, lmin, lmax)
                score = w[0] * s + w[1] * c + w[2] * g + w[3]
                next unless score > best_score

                best_score = score
                best = [lmin, step, k]
              end
              z += 1
            end
            k += 1
          end
        end
        break if stop_j

        j += 1
      end
      return nil unless best

      lmin, step, k = best
      Array.new(k) do |idx|
        v = lmin + idx * step
        # Snap float noise (0.30000000000000004 -> 0.3) to the step's precision.
        # (No cap at 15 places: steps of 1e-20 need 22.)
        decimals = [[-Math.log10(step).floor + 2, 0].max, 330].min
        v = v.round(decimals)
        v.abs < step * 1e-9 ? 0.0 : v
      end
    end

    READABLE_MANTISSAS = [1.0, 2.0, 2.5, 5.0].freeze

    def readable_step?(multiple)
      mant = multiple / (10.0**Math.log10(multiple).floor)
      READABLE_MANTISSAS.any? { |r| (mant - r).abs < 1e-9 }
    end

    def simplicity(i, n, j, lmin, lmax, lstep)
      eps = 1e-10
      rem = lmin % lstep
      v = ((rem < eps || lstep - rem < eps) && lmin <= 0 && lmax >= 0) ? 1 : 0
      1.0 - (i - 1).to_f / (n - 1) - j + v
    end

    def simplicity_max(i, n, j)
      2.0 - (i - 1).to_f / (n - 1) - j
    end

    def coverage(dmin, dmax, lmin, lmax)
      range = dmax - dmin
      1.0 - 0.5 * ((dmax - lmax)**2 + (dmin - lmin)**2) / ((0.1 * range)**2)
    end

    def coverage_max(dmin, dmax, span)
      range = dmax - dmin
      return 1.0 unless span > range

      half = (span - range) / 2.0
      1.0 - 0.5 * (2 * half**2) / ((0.1 * range)**2)
    end

    def density(k, m, dmin, dmax, lmin, lmax)
      r = (k - 1).to_f / (lmax - lmin)
      rt = (m - 1).to_f / ([lmax, dmax].max - [dmin, lmin].min)
      2.0 - [r / rt, rt / r].max
    end

    def density_max(k, m)
      k >= m ? 2.0 - (k - 1).to_f / (m - 1) : 1.0
    end

    # Classic Heckbert nice-number fallback (kept for pathological ranges).
    def heckbert_ticks(dmin, dmax, count)
      range = nice_number(dmax - dmin, round: false)
      step = nice_number(range / (count - 1).to_f, round: true)
      step = 1.0 if step <= 0 || !step.finite?

      first = (dmin / step).ceil * step
      last = (dmax / step).floor * step
      ticks = []
      val = first
      eps = step * 1e-7
      guard = 0
      while val <= last + eps && guard < 200
        ticks << (val.abs < eps ? 0.0 : val)
        val += step
        guard += 1
      end
      ticks
    end

    # Computes decade tick values for log scales in data coordinates.
    def log_ticks(dmin, dmax, base: 10.0)
      lo, hi = [dmin.to_f, dmax.to_f].minmax
      hi = Float::MAX unless hi.finite?
      dmin = [lo, 1e-300].max
      dmax = [hi, dmin * base].max
      log_b = Math.log(base)
      e_min = (Math.log(dmin) / log_b).ceil
      e_max = (Math.log(dmax) / log_b).floor
      if e_max < e_min
        e_min = (Math.log(dmin) / log_b).floor
        e_max = (Math.log(dmax) / log_b).ceil
      end
      span = e_max - e_min

      stride = if span <= 8
                 1
               elsif span <= 16
                 2
               else
                 (span / 6.0).ceil
               end

      ticks = []
      e = e_min
      while e <= e_max
        val = base**e
        ticks << val if val >= dmin * (1.0 - 1e-9) && val <= dmax * (1.0 + 1e-9)
        e += stride
      end
      ticks = [base**e_min, base**e_max] if ticks.empty?
      ticks
    end

    # Computes evenly spaced minor ticks between major ticks, excluding major positions.
    def linear_minor_ticks(major_ticks, dmin, dmax, subdivisions: 5)
      lo, hi = [dmin.to_f, dmax.to_f].minmax
      return [] if major_ticks.nil? || major_ticks.length < 2

      sorted = major_ticks.map(&:to_f).sort
      major_step = (sorted[1] - sorted[0]).abs
      return [] if major_step < 1e-15

      sub = [subdivisions.to_i, 2].max
      minor_step = major_step / sub.to_f
      eps = minor_step * 1e-4

      start_val = (lo / minor_step).ceil * minor_step
      minors = []
      v = start_val
      guard = 0
      while v <= hi + eps && guard < 500
        unless sorted.any? { |m| (m - v).abs < eps }
          minors << (v.abs < eps ? 0.0 : v)
        end
        v += minor_step
        guard += 1
      end
      minors
    end

    # Computes classic logarithmic minor ticks (e.g. 2..9 in every decade for base 10).
    def log_minor_ticks(dmin, dmax, base: 10.0)
      lo, hi = [dmin.to_f, dmax.to_f].minmax
      hi = Float::MAX unless hi.finite?
      lo = [lo, 1e-300].max
      hi = [hi, lo * base].max
      log_b = Math.log(base)
      e_min = (Math.log(lo) / log_b).floor
      e_max = (Math.log(hi) / log_b).ceil
      return [] if (e_max - e_min) > 12

      subs = base == 10.0 ? (2..9).to_a : [base * 0.5]
      minors = []
      (e_min..e_max).each do |e|
        decade = base**e
        subs.each do |m|
          val = m * decade
          minors << val if val > lo * (1.0 + 1e-9) && val < hi * (1.0 - 1e-9)
        end
      end
      minors
    end

    # Computes evenly spaced ticks for symlog scales in data coordinates.
    def symlog_ticks(dmin, dmax, scale, target_count: 6)
      tmin = scale.transform(dmin)
      tmax = scale.transform(dmax)
      linear_ticks(tmin, tmax, target_count: target_count).map { |t| scale.inverse(t) }
    end

    # Calendar-aware step ladder: [unit, multiple, approx_seconds].
    DATETIME_STEPS = [
      [:second, 1, 1], [:second, 5, 5], [:second, 15, 15], [:second, 30, 30],
      [:minute, 1, 60], [:minute, 5, 300], [:minute, 15, 900], [:minute, 30, 1800],
      [:hour, 1, 3600], [:hour, 3, 10_800], [:hour, 6, 21_600], [:hour, 12, 43_200],
      [:day, 1, 86_400], [:day, 2, 172_800], [:week, 1, 604_800], [:week, 2, 1_209_600],
      [:month, 1, 2_629_746], [:month, 2, 5_259_492], [:month, 3, 7_889_238], [:month, 6, 15_778_476],
      [:year, 1, 31_556_952], [:year, 2, 63_113_904], [:year, 5, 157_784_760], [:year, 10, 315_569_520],
      [:year, 25, 788_923_800], [:year, 50, 1_577_847_600], [:year, 100, 3_155_695_200]
    ].freeze

    # Computes calendar-aligned ticks (midnights, Mondays, month and year starts) in the
    # given time zone (see TimeZones.resolve) for Unix epoch ranges.
    def datetime_ticks(tmin, tmax, target_count: 6, tz: nil, fiscal_start: nil)
      tmin, tmax = [tmin.to_f, tmax.to_f].minmax
      span = tmax - tmin
      return [tmin] if span < 1.0

      zone = TimeZones.resolve(tz)
      count = [target_count.to_i, 2].max
      ticks = nil
      DATETIME_STEPS.each do |(unit, mult, secs)|
        next if span / secs > count * 2 + 2

        candidate = calendar_sequence(tmin, tmax, unit, mult, zone, fiscal_start: fiscal_start)
        next if candidate.size > count + 1

        ticks = candidate
        break
      end
      ticks ||= calendar_sequence(tmin, tmax, :year, (span / 31_556_952 / count).ceil.clamp(1, 10_000), zone,
                                  fiscal_start: fiscal_start)
      ticks = [tmin, tmax] if ticks.size < 2
      ticks
    end

    # fiscal_start: month (1-12) that quarter, half-year and year steps align to.
    def calendar_sequence(tmin, tmax, unit, mult, zone = TimeZones::UTC, fiscal_start: nil)
      t0 = zone.at(tmin)
      ticks = []
      case unit
      when :second, :minute, :hour
        secs = { second: 1, minute: 60, hour: 3600 }[unit] * mult
        off = zone.offset_at(tmin)
        v = ((tmin + off) / secs).ceil * secs - off
        while v <= tmax + 1e-6 && ticks.size < 500
          ticks << v.to_f
          v += secs
        end
      when :day, :week
        date = Date.new(t0.year, t0.month, t0.day)
        date += 1 if zone.local(date.year, date.month, date.day) < tmin - 1e-6
        date += (8 - date.cwday) % 7 if unit == :week
        step = unit == :week ? 7 * mult : mult
        loop do
          v = zone.local(date.year, date.month, date.day)
          break if v > tmax + 1e-6 || ticks.size >= 500

          ticks << v
          date += step
        end
      when :month
        y = t0.year
        base = fiscal_start && [3, 6, 12].include?(mult) ? fiscal_start : 1
        idx = ((t0.month - base) % 12) / mult * mult
        mo = base + idx
        mo -= 12 if mo > 12
        y -= 1 if mo > t0.month # the aligned start is in the previous calendar year
        loop do
          v = zone.local(y, mo, 1)
          break if v > tmax + 1e-6 || ticks.size >= 500

          ticks << v if v >= tmin - 1e-6
          mo += mult
          while mo > 12
            mo -= 12
            y += 1
          end
        end
      when :year
        fm = fiscal_start || 1
        y = (t0.year / mult) * mult
        y -= mult if zone.local(y, fm, 1) > tmin
        loop do
          v = zone.local(y, fm, 1)
          break if v > tmax + 1e-6 || ticks.size >= 500

          ticks << v if v >= tmin - 1e-6
          y += mult
        end
      end
      ticks
    end

    # Concise labels for a run of date ticks: only what changes is printed, and
    # context (year, month, day) appears once where it changes.
    #   months: "Nov 2024", "Dec", "2025", "Feb"      days: "Jan 6", "13", "20", "Feb 3"
    #   hours:  "Jan 6", "06:00", "12:00", "Jan 7"
    def datetime_labels(ticks, tz: nil, fiscal_start: nil, fiscal_label: nil)
      zone = TimeZones.resolve(tz)
      times = ticks.map { |t| zone.at(t) }
      return [] if times.empty?

      midnight = times.all? { |t| t.hour.zero? && t.min.zero? && t.sec.zero? }
      if fiscal_start && midnight && times.all? { |t| t.day == 1 && ((t.month - fiscal_start) % 3).zero? }
        return fiscal_labels(times, fiscal_start, fiscal_label)
      end

      if midnight && times.all? { |t| t.month == 1 && t.day == 1 }
        times.map { |t| t.year.to_s }
      elsif midnight && times.all? { |t| t.day == 1 }
        times.each_with_index.map do |t, i|
          if t.month == 1 then t.year.to_s
          elsif i.zero? then t.strftime("%b %Y")
          else t.strftime("%b")
          end
        end
      elsif midnight
        multi_year = times.map(&:year).uniq.size > 1
        times.each_with_index.map do |t, i|
          prev = i.zero? ? nil : times[i - 1]
          if prev.nil? then t.strftime(multi_year ? "%b %-d, %Y" : "%b %-d")
          elsif prev.year != t.year then t.strftime("%b %-d, %Y")
          elsif prev.month != t.month then t.strftime("%b %-d")
          else t.strftime("%-d")
          end
        end
      else
        fmt = times.all? { |t| t.sec.zero? } ? "%H:%M" : "%H:%M:%S"
        times.each_with_index.map do |t, i|
          prev = i.zero? ? nil : times[i - 1]
          new_day = prev.nil? || prev.to_date != t.to_date
          if new_day && t.hour.zero? && t.min.zero? && t.sec.zero? then t.strftime("%b %-d")
          elsif i.zero? then t.strftime("%b %-d #{fmt}")
          else t.strftime(fmt)
          end
        end
      end
    end

    # "FY26" for fiscal-year ticks; "Q1 FY26", "Q2", ... for quarter ticks (year shown on Q1
    # and on the first tick).
    def fiscal_labels(times, start, label)
      if times.all? { |t| t.month == start }
        return times.map { |t| Fiscal.year_label(Fiscal.year_and_quarter(t, start: start, label: label)[0]) }
      end

      times.each_with_index.map do |t, i|
        _, q = Fiscal.year_and_quarter(t, start: start, label: label)
        Fiscal.quarter_label(t, start: start, label: label, with_year: i.zero? || q == 1)
      end
    end

    # Formats a numeric tick value cleanly (supports :auto, :compact, :currency, :percent, or Proc).
    # Formats a tick value. Styles: :auto (groups digits from 10,000), :compact (12.5K),
    # :grouped, :integer, :si (4.7k, 12µ), :bytes (1.5 MiB), :percent, :scientific,
    # :currency (Rbplot.config.currency) or an ISO code style such as :inr, :eur, :gbp.
    # Respects Rbplot.config.locale (decimal mark, grouping, Indian lakh/crore).
    def format_number(val, style: :auto, prefix: "", suffix: "", locale: nil)
      return style.call(val).to_s if style.respond_to?(:call)

      v = val.to_f
      return trim_float(v) unless v.finite?

      v = 0.0 if v.abs < 1e-300 # also turns -0.0 into 0
      style = style.to_sym if style.is_a?(String)
      "#{prefix}#{NumberFormat.apply(v, style, locale: locale)}#{suffix}"
    end

    def format_log(val, base: 10.0)
      v = val.to_f
      return "0" if v <= 0

      exp = Math.log(v) / Math.log(base)
      if (exp - exp.round).abs < 1e-6
        e = exp.round
        if base == 10.0 && e.between?(-2, 5)
          NumberFormat.plain(v, group: v >= 10_000)
        else
          "#{base.to_i}^{#{e}}"
        end
      else
        trim_float(v, 3)
      end
    end

    # A single date value at a precision suited to the visible span (tooltips, readouts).
    def format_datetime(epoch, span_seconds, tz: nil)
      t = TimeZones.resolve(tz).at(epoch.to_f)
      if span_seconds < 86_400 * 2
        t.strftime(t.sec.zero? ? "%b %-d %H:%M" : "%b %-d %H:%M:%S")
      elsif span_seconds < 86_400 * 550
        t.strftime("%b %-d, %Y")
      else
        t.strftime("%b %Y")
      end
    end

    def nice_number(range, round:)
      return 1.0 if range <= 0 || !range.finite?

      exponent = Math.log10(range).floor
      fraction = range / (10.0**exponent)
      nice_fraction = if round
                        if fraction < 1.5
                          1.0
                        elsif fraction < 3.0
                          2.0
                        elsif fraction < 7.0
                          5.0
                        else
                          10.0
                        end
                      else
                        if fraction <= 1.0
                          1.0
                        elsif fraction <= 2.0
                          2.0
                        elsif fraction <= 5.0
                          5.0
                        else
                          10.0
                        end
                      end
      nice_fraction * (10.0**exponent)
    end

    def format_compact(v)
      sign = v < 0 ? "-" : ""
      av = v.abs
      if av >= 1e12
        "#{sign}#{trim_float(av / 1e12, 2)}T"
      elsif av >= 1e9
        "#{sign}#{trim_float(av / 1e9, 2)}B"
      elsif av >= 1e6
        "#{sign}#{trim_float(av / 1e6, 2)}M"
      elsif av >= 1e3
        "#{sign}#{trim_float(av / 1e3, 2)}K"
      elsif av > 0 && av < 1e-3
        format("%.1e", v)
      else
        "#{sign}#{trim_float(av, 2)}"
      end
    end

    def trim_float(v, max_decimals = 4)
      return v.nan? ? "NaN" : (v.positive? ? "∞" : "-∞") unless v.finite?
      return "0" if v.abs < 1e-12
      return v.round.to_s if (v - v.round).abs < 1e-9

      format("%.#{max_decimals}f", v).sub(/0+\z/, "").sub(/\.\z/, "")
    end
  end
end
