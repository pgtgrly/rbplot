# frozen_string_literal: true

require "time"

module Rbplot
  # Nice-number tick placement (Heckbert / Wilkinson) and clean label formatting.
  module Ticker
    module_function

    # Computes human-friendly nice tick values spanning [dmin, dmax].
    def linear_ticks(dmin, dmax, target_count: 6)
      dmin = dmin.to_f
      dmax = dmax.to_f
      dmin, dmax = dmax, dmin if dmin > dmax

      if (dmax - dmin).abs < 1e-15
        delta = dmin.zero? ? 1.0 : (dmin.abs * 0.2)
        dmin -= delta
        dmax += delta
      end

      count = [target_count.to_i, 2].max
      range = nice_number(dmax - dmin, round: false)
      step = nice_number(range / (count - 1).to_f, round: true)
      step = 1.0 if step <= 0 || !step.finite?

      first = (dmin / step).ceil * step
      last = (dmax / step).floor * step

      ticks = []
      val = first
      guard = 0
      eps = step * 1e-7
      while val <= last + eps && guard < 200
        cleaned = val.abs < eps ? 0.0 : val
        ticks << cleaned
        val += step
        guard += 1
      end

      ticks = [dmin, dmax] if ticks.empty?
      ticks
    end

    # Computes decade tick values for log scales in data coordinates.
    def log_ticks(dmin, dmax, base: 10.0)
      lo, hi = [dmin.to_f, dmax.to_f].minmax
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

    # Computes clean calendar/clock ticks for Unix epoch ranges.
    def datetime_ticks(tmin, tmax, target_count: 6)
      tmin, tmax = [tmin.to_f, tmax.to_f].minmax
      span = (tmax - tmin).abs
      return [tmin] if span < 1.0

      count = [target_count.to_i, 2].max
      raw_step = span / (count - 1).to_f

      # Candidate intervals in seconds (1m..1y with smooth multi-day steps)
      candidates = [
        60, 300, 900, 1800, 3600, 10_800, 21_600, 43_200,
        86_400, 172_800, 259_200, 345_600, 432_000, 604_800,
        864_000, 1_209_600, 2_592_000, 5_184_000, 7_776_000, 15_552_000, 31_536_000
      ]
      step = candidates.find { |c| c >= raw_step } || (31_536_000 * (raw_step / 31_536_000.0).ceil)

      first = (tmin / step).ceil * step
      ticks = []
      v = first
      guard = 0
      while v <= tmax + 1e-6 && guard < 100
        ticks << v.to_f
        v += step
        guard += 1
      end
      ticks = [tmin, tmax] if ticks.size < 2
      ticks
    end

    # Formats a numeric tick value cleanly (supports :auto, :compact, :currency, :percent, or Proc).
    def format_number(val, style: :auto, prefix: "", suffix: "")
      return style.call(val).to_s if style.respond_to?(:call)

      v = val.to_f
      v = 0.0 if v.abs < 1e-12

      formatted = case style
                  when :percent
                    "#{trim_float(v * 100.0, 2)}%"
                  when :currency
                    "#{v < 0 ? '-' : ''}$#{format_compact(v.abs)}"
                  when :compact
                    format_compact(v)
                  when :scientific
                    format("%.2e", v)
                  else
                    if v != 0.0 && (v.abs >= 1e6 || v.abs < 1e-3)
                      format_compact(v)
                    else
                      trim_float(v, 4)
                    end
                  end
      "#{prefix}#{formatted}#{suffix}"
    end

    def format_log(val, base: 10.0)
      v = val.to_f
      return "0" if v <= 0

      exp = Math.log(v) / Math.log(base)
      if (exp - exp.round).abs < 1e-6
        e = exp.round
        if base == 10.0 && e.between?(-2, 4)
          trim_float(v, 4)
        else
          "#{base.to_i}^{#{e}}"
        end
      else
        trim_float(v, 3)
      end
    end

    def format_datetime(epoch, span_seconds)
      t = Time.at(epoch.to_f).utc
      if span_seconds < 86_400 * 2
        t.strftime("%H:%M")
      elsif span_seconds < 86_400 * 90
        t.strftime("%b %d")
      elsif span_seconds < 86_400 * 550
        t.strftime("%b %Y")
      else
        t.strftime("%Y")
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
      return "0" if v.abs < 1e-12
      return v.round.to_s if (v - v.round).abs < 1e-9

      format("%.#{max_decimals}f", v).sub(/0+\z/, "").sub(/\.\z/, "")
    end
  end
end
