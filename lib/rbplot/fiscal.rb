# frozen_string_literal: true

require "date"

module Rbplot
  # Fiscal years and quarters.
  #
  #   Rbplot.configure { |c| c.fiscal_year_start = 4 }   # April to March (India, UK, Japan)
  #   ax.fiscal_year_start = 10                           # or per axes (US federal)
  #
  # Date axes then put quarter and year ticks on fiscal boundaries and label them
  # "Q1 FY26" and "FY26". A fiscal year is named after the calendar year it ends in
  # (April 2025 to March 2026 is FY26), unless `fiscal_year_label = :start`.
  module Fiscal
    # Fixed-date national holidays in India. Movable ones (Diwali, Holi, Eid...) change every
    # year: pass them yourself, e.g. holidays: { Date.new(2026, 11, 8) => "Diwali" }.
    INDIA_HOLIDAYS = { [1, 26] => "Republic Day", [8, 15] => "Independence Day", [10, 2] => "Gandhi Jayanti" }.freeze

    module_function

    def start_month(axes_value = nil)
      m = (axes_value || Rbplot.config.fiscal_year_start || 1).to_i
      raise InvalidStyleError, "fiscal_year_start must be a month number 1-12" unless m.between?(1, 12)

      m
    end

    def label_mode(axes_value = nil)
      (axes_value || Rbplot.config.fiscal_year_label || :end).to_sym
    end

    # [fiscal_year, quarter] for a date or time; the year follows label_mode.
    def year_and_quarter(date, start: nil, label: nil)
      d = date.respond_to?(:to_date) ? date.to_date : date
      s = start_month(start)
      months_in = (d.month - s) % 12
      begins = d.month >= s ? d.year : d.year - 1
      year = label_mode(label) == :start || s == 1 ? begins : begins + 1
      [year, months_in / 3 + 1]
    end

    def year_label(year)
      "FY#{format('%02d', year % 100)}"
    end

    def quarter_label(date, start: nil, label: nil, with_year: true)
      y, q = year_and_quarter(date, start: start, label: label)
      with_year ? "Q#{q} #{year_label(y)}" : "Q#{q}"
    end

    # Sums (or another aggregate) per fiscal quarter, in order: { "Q1 FY26" => 12.0, ... }.
    def quarterly(date_values, start: nil, label: nil, agg: :sum)
      groups = Hash.new { |h, k| h[k] = [] }
      date_values.each do |d, v|
        y, q = year_and_quarter(d, start: start, label: label)
        groups[[y, q]] << v.to_f
      end
      groups.sort.to_h do |(y, q), vals|
        value = case agg
                when :sum then vals.sum
                when :mean then vals.sum / vals.length
                when :count then vals.length.to_f
                when :max then vals.max
                when :min then vals.min
                else raise InvalidStyleError, "agg must be :sum, :mean, :count, :max or :min"
                end
        ["Q#{q} #{year_label(y)}", value]
      end
    end

    def yearly(date_values, start: nil, label: nil)
      out = Hash.new(0.0)
      date_values.sort_by(&:first).each { |d, v| out[year_label(year_and_quarter(d, start: start, label: label)[0])] += v.to_f }
      out
    end

    # { Date => name } for a holiday option: :in (fixed Indian national holidays), a Hash, or
    # an Array of dates. Years come from the dates being plotted.
    def holidays(spec, years)
      case spec
      when nil, false then {}
      when :in, :india, "in"
        years.flat_map { |y| INDIA_HOLIDAYS.map { |(m, d), name| [Date.new(y, m, d), name] } }.to_h
      when Hash then spec.to_h { |k, v| [k.respond_to?(:to_date) ? k.to_date : Date.parse(k.to_s), v.to_s] }
      when Array then spec.to_h { |k| [k.respond_to?(:to_date) ? k.to_date : Date.parse(k.to_s), "Holiday"] }
      else raise InvalidStyleError, "holidays: must be :in, a Hash of date => name or an Array of dates"
      end
    end
  end
end
