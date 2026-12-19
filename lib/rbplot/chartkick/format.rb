# frozen_string_literal: true

module Rbplot
  module Chartkick
    # Chartkick's number formatting (prefix, suffix, thousands, decimal, precision,
    # round, zeros, bytes), ported from chartkick.js so labels read the same.
    #
    # Axis ticks use the axis rules (prefix, suffix, separators and byte units; no
    # rounding), as Chartkick does. Value labels (data_labels: true, pie and geo values)
    # use the value rules, which also apply precision/round/zeros.
    module Format
      BYTE_SUFFIXES = %w[bytes KB MB GB TB PB EB].freeze
      KEYS = %i[prefix suffix thousands decimal precision round zeros bytes].freeze
      EXACT_KEYS = %i[thousands decimal precision round zeros bytes].freeze

      module_function

      # Formats one value. opts: the chart options (symbol keys); byte_scale: the
      # 1024-power unit for byte axes (see byte_scale).
      def format_value(value, opts, axis: false, byte_scale: nil)
        return "" if value.nil?

        value = value.to_f
        return value.nan? ? "NaN" : (value.positive? ? "∞" : "-∞") unless value.finite?

        if !exact?(opts)
          return "#{sign_and_prefix(value, opts)}#{NumberFormat.apply(opts[:prefix] ? value.abs : value, :auto)}#{opts[:suffix]}"
        end

        pre = ""
        if opts[:prefix]
          if value.negative?
            value = -value
            pre += "-"
          end
          pre += opts[:prefix].to_s
        end
        suffix = opts[:suffix].to_s
        precision = opts[:precision]
        round = opts[:round]
        raise ArgumentError, "Use either round or precision, not both" if !precision.nil? && !round.nil?

        if opts[:bytes]
          value, suffix, precision = bytes(value, axis ? (byte_scale || 1) : nil, precision, round)
        end

        str = if axis
                js_number(value)
              elsif !precision.nil?
                to_precision(value, precision.to_i, opts[:zeros])
              elsif !round.nil?
                to_round(value, round.to_i, opts[:zeros])
              else
                js_number(value)
              end
        str = separators(str, opts) if opts[:thousands] || opts[:decimal]
        "#{pre}#{str}#{suffix}"
      end

      # True when any option asks for Chartkick's exact number rules; otherwise the
      # number body uses rbplot's own grouping and compaction (12,000, 1.2M).
      def exact?(opts)
        EXACT_KEYS.any? { |k| !opts[k].nil? && opts[k] != false }
      end

      def any?(opts)
        KEYS.any? { |k| !opts[k].nil? && opts[k] != false }
      end

      def sign_and_prefix(value, opts)
        return "" unless opts[:prefix]

        "#{'-' if value.negative?}#{opts[:prefix]}"
      end

      # Largest power of 1024 not above the biggest absolute value (chartkick's calculateScale).
      def byte_scale(values)
        max = values.compact.map { |v| v.to_f.abs }.select(&:finite?).max || 0.0
        scale = 1
        while max >= 1024
          scale *= 1024
          max /= 1024.0
        end
        scale
      end

      def bytes(value, scale, precision, round)
        negative = value.negative?
        value = -value if negative
        base = scale || value
        idx = 0
        unit = 1
        while idx < BYTE_SUFFIXES.length - 1 && base >= unit * 1024
          unit *= 1024
          idx += 1
        end
        value /= unit.to_f
        if precision.nil? && round.nil?
          if value >= 1023.5 && idx < BYTE_SUFFIXES.length - 1
            value = 1.0
            idx += 1
          end
          precision = value >= 1000 ? 4 : 3
        end
        value = -value if negative
        [value, " #{BYTE_SUFFIXES[idx]}", precision]
      end

      # JavaScript's Number#toString for the values a chart shows: integers without
      # ".0", float noise from tick arithmetic trimmed.
      def js_number(v)
        v = v.to_f
        v = v.round(10) if v.abs < 1e15
        return v.round.to_s if v == v.round && v.abs < 1e21

        s = v.to_s
        s.include?("e") ? format("%.10g", v) : s
      end

      # Number#toPrecision, then parseFloat unless zeros: true.
      def to_precision(v, digits, zeros)
        digits = digits.clamp(1, 100)
        return zeros ? format("%.#{digits - 1}f", 0.0) : "0" if v.zero?

        exp = Math.log10(v.abs).floor
        decimals = digits - 1 - exp
        rounded = decimals.negative? ? (v / 10**-decimals).round * 10**-decimals : v.round(decimals)
        if zeros && decimals.positive?
          format("%.#{decimals}f", rounded)
        else
          js_number(rounded)
        end
      end

      # Number#toFixed(round), then parseFloat unless zeros: true. Negative round
      # rounds to tens, hundreds, ...
      def to_round(v, digits, zeros)
        if digits.negative?
          num = 10**-digits
          return js_number((v / num).round * num)
        end
        fixed = format("%.#{digits}f", v)
        zeros ? fixed : js_number(fixed.to_f)
      end

      def separators(str, opts)
        int, frac = str.split(".", 2)
        sign = int.start_with?("-") ? "-" : ""
        int = int.delete_prefix("-")
        int = int.gsub(/\B(?=(\d{3})+(?!\d))/, opts[:thousands].to_s) if opts[:thousands]
        out = "#{sign}#{int}"
        out += "#{opts[:decimal] || '.'}#{frac}" if frac
        out
      end
    end
  end
end
