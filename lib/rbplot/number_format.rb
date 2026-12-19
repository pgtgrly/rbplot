# frozen_string_literal: true

module Rbplot
  # Locale-aware number formatting: digit grouping (including Indian lakh/crore),
  # decimal marks, compact suffixes, SI and IEC prefixes, and currencies by ISO code.
  module NumberFormat
    LOCALES = {
      en: { decimal: ".", group: ",", indian: false },
      ja: { decimal: ".", group: ",", indian: false },
      de: { decimal: ",", group: ".", indian: false },
      es: { decimal: ",", group: ".", indian: false },
      it: { decimal: ",", group: ".", indian: false },
      pt: { decimal: ",", group: ".", indian: false },
      fr: { decimal: ",", group: "\u202F", indian: false },
      in: { decimal: ".", group: ",", indian: true }
    }.freeze

    # ISO 4217 code => [symbol, groups the Indian way?]
    CURRENCIES = {
      "USD" => ["$", false], "EUR" => ["€", false], "GBP" => ["£", false], "INR" => ["₹", true],
      "JPY" => ["¥", false], "CNY" => ["CN¥", false], "KRW" => ["₩", false], "BRL" => ["R$", false],
      "CAD" => ["CA$", false], "AUD" => ["A$", false], "CHF" => ["CHF ", false], "SGD" => ["S$", false],
      "MXN" => ["MX$", false], "ZAR" => ["R", false], "SEK" => ["kr ", false], "NZD" => ["NZ$", false]
    }.freeze

    CURRENCY_STYLES = CURRENCIES.keys.to_h { |code| [code.downcase.to_sym, code] }.freeze

    SI_UP = [[1e15, "P"], [1e12, "T"], [1e9, "G"], [1e6, "M"], [1e3, "k"]].freeze
    SI_DOWN = [[1e-3, "m"], [1e-6, "µ"], [1e-9, "n"], [1e-12, "p"]].freeze
    IEC = [[1024.0**5, "PiB"], [1024.0**4, "TiB"], [1024.0**3, "GiB"], [1024.0**2, "MiB"], [1024.0, "KiB"]].freeze

    STYLES = (%i[auto compact grouped thousands si bytes currency percent scientific integer] +
              CURRENCY_STYLES.keys).freeze

    BCP47 = { en: "en-US", in: "en-IN", de: "de-DE", fr: "fr-FR", es: "es-ES", it: "it-IT", pt: "pt-BR", ja: "ja-JP" }.freeze

    module_function

    # Browser locale tag for the interactive widgets (Intl / toLocaleString), e.g. "en-IN".
    def bcp47(locale = nil)
      key = (locale || Rbplot.config.locale).to_s.downcase.tr("-", "_").split("_").first.to_sym
      BCP47[key] || "en-US"
    end

    def locale_info(locale)
      LOCALES[(locale || Rbplot.config.locale).to_s.downcase.tr("-", "_").split("_").first.to_sym] ||
        (locale.to_s =~ /_in\z/i ? LOCALES[:in] : LOCALES[:en])
    end

    # Formats `v` with up to `max_decimals` decimals (trailing zeros dropped) and
    # digit grouping when `group` is true.
    def plain(v, max_decimals: 4, group: false, locale: nil, indian: nil)
      return (v.nan? ? "NaN" : (v.positive? ? "∞" : "−∞")) if v.is_a?(Float) && !v.finite?
      info = locale_info(locale)
      indian = info[:indian] if indian.nil?
      return "0" if v.abs < 1e-12

      str = if (v - v.round).abs < 1e-9 && v.abs < 1e15
              v.round.abs.to_s
            else
              format("%.#{max_decimals}f", v.abs).sub(/0+\z/, "").sub(/\.\z/, "")
            end
      int, frac = str.split(".")
      int = group_digits(int, info[:group], indian) if group
      out = frac ? "#{int}#{info[:decimal]}#{frac}" : int
      v.negative? ? "-#{out}" : out
    end

    def group_digits(int, sep, indian)
      return int if int.length <= 3

      if indian
        head = int[0...-3]
        tail = int[-3..]
        "#{head.reverse.scan(/\d{1,2}/).join(sep.reverse).reverse}#{sep}#{tail}"
      else
        int.reverse.scan(/\d{1,3}/).join(sep.reverse).reverse
      end
    end

    def compact(v, locale: nil, indian: nil, decimals: 2)
      return (v.nan? ? "NaN" : (v.positive? ? "∞" : "−∞")) if v.is_a?(Float) && !v.finite?
      info = locale_info(locale)
      indian = info[:indian] if indian.nil?
      sign = v.negative? ? "-" : ""
      av = v.abs
      # Past a thousand trillion a suffix still leaves a long run of digits ("2000…000T").
      return scientific(v) if av >= 1e15

      steps = if indian
                [[1e7, "Cr"], [1e5, "L"], [1e3, "K"]]
              else
                [[1e12, "T"], [1e9, "B"], [1e6, "M"], [1e3, "K"]]
              end
      steps.each do |div, suffix|
        return "#{sign}#{plain(av / div, max_decimals: decimals, locale: locale)}#{suffix}" if av >= div
      end
      return format("%.1e", v) if av.positive? && av < 1e-3

      "#{sign}#{plain(av, max_decimals: decimals, locale: locale)}"
    end

    # 2e+99, 1.25e+15: the shortest mantissa (up to four digits) that keeps nice ticks apart.
    def scientific(v)
      mantissa, exp = Kernel.format("%.3e", v).split("e")
      "#{mantissa.sub(/\.?0+\z/, '')}e#{exp}"
    end

    def si(v, locale: nil)
      av = v.abs
      return "0" if av < 1e-15

      sign = v.negative? ? "-" : ""
      (SI_UP + [[1.0, ""]] + SI_DOWN).each do |div, prefix|
        return "#{sign}#{plain(av / div, max_decimals: 2, locale: locale)}#{prefix}" if av >= div * (1 - 1e-12)
      end
      format("%.1e", v)
    end

    def bytes(v, locale: nil)
      av = v.abs
      sign = v.negative? ? "-" : ""
      IEC.each do |div, unit|
        return "#{sign}#{plain(av / div, max_decimals: 1, locale: locale)} #{unit}" if av >= div
      end
      "#{sign}#{plain(av, max_decimals: 0, locale: locale)} B"
    end

    def currency(v, code: nil, locale: nil, compact_above: 1e6)
      code = (code || Rbplot.config.currency || "USD").to_s.upcase
      symbol, indian = CURRENCIES.fetch(code, ["#{code} ", false])
      indian ||= locale_info(locale)[:indian]
      av = v.abs
      body = if av >= compact_above
               compact(av, locale: locale, indian: indian)
             else
               plain(av, max_decimals: av >= 100 ? 0 : 2, group: true, locale: locale, indian: indian)
             end
      suffix_locale = %i[de fr es it pt].include?((locale || Rbplot.config.locale).to_s.split("_").first.to_sym)
      formatted = suffix_locale ? "#{body} #{symbol.strip}" : "#{symbol}#{body}"
      v.negative? ? "-#{formatted}" : formatted
    end

    # Entry point used by Ticker.format_number.
    def apply(v, style, locale: nil)
      if v.is_a?(Float) && !v.finite?
        return "NaN" if v.nan?

        return v.positive? ? "∞" : "−∞"
      end

      case style
      when :auto, nil
        if v != 0.0 && (v.abs >= 1e6 || v.abs < 1e-3) then compact(v, locale: locale)
        else plain(v, group: v.abs >= 10_000, locale: locale)
        end
      when :compact then compact(v, locale: locale)
      when :grouped, :thousands then plain(v, group: true, locale: locale)
      when :integer then plain(v.round.to_f, group: true, locale: locale)
      when :si then si(v, locale: locale)
      when :bytes then bytes(v, locale: locale)
      when :currency then currency(v, locale: locale)
      when :percent then "#{plain(v * 100.0, max_decimals: 2, locale: locale)}%"
      when :scientific then Kernel.format("%.2e", v)
      else
        code = CURRENCY_STYLES[style]
        code ? currency(v, code: code, locale: locale) : plain(v, locale: locale)
      end
    end
  end
end
