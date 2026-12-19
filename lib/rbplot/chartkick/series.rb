# frozen_string_literal: true

require "date"
require "time"

module Rbplot
  module Chartkick
    # Turns Chartkick data shapes into series of [x, y] pairs, and decides the x type
    # the way chartkick.js does (numbers, then dates, else strings).
    #
    #   { x => y }                                  one series
    #   [[x, y], ...]                               one series
    #   [{ name:, data:, color: }, ...]             several series (string or symbol keys)
    #   { [series, x] => y }                        several series (group(:a).group_by_day(:b).count)
    module Series
      Entry = Struct.new(:name, :data, :color, :options)

      DATE_RE = /\A(\d{4})-?(\d{2})-?(\d{2})\z/
      TIME_RE = /\A\d{4}-\d{2}-\d{2}[ T]\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?\s*(?:Z|UTC|[+-]\d{2}:?\d{2})?\z/i
      MONTH_RE = /\A(\d{4})-(\d{2})\z/
      SERIES_KEYS = %w[name data color dataset points curve library stack].freeze

      module_function

      # => [entries, single_series_format]
      def parse(raw, label: nil)
        raw = raw.to_a if !raw.is_a?(Hash) && !raw.is_a?(Array) && raw.respond_to?(:to_a)
        case raw
        when nil
          [[], true]
        when Hash
          first = raw.keys.first
          if first.is_a?(Array) && first.length == 2
            groups = {}
            raw.each { |(name, x), y| (groups[name] ||= []) << [x, y] }
            [groups.map { |name, data| Entry.new(name.nil? ? "" : name.to_s, data, nil, {}) }, false]
          else
            [[Entry.new(label&.to_s, raw.to_a, nil, {})], true]
          end
        when Array
          if raw.first.is_a?(Hash)
            [raw.map { |s| series_entry(s) }, false]
          else
            [[Entry.new(label&.to_s, pairs(raw), nil, {})], true]
          end
        else
          raise ArgumentError, "Unsupported chart data: #{raw.class} (use a Hash, an Array or a URL)"
        end
      end

      def series_entry(hash)
        h = hash.to_h { |k, v| [k.to_s, v] }
        opts = h.slice(*SERIES_KEYS[3..]).to_h { |k, v| [k.to_sym, v] }
        Entry.new(h["name"].nil? ? nil : h["name"].to_s, pairs(h["data"]), h["color"], opts)
      end

      def pairs(data)
        case data
        when nil then []
        when Hash then data.to_a
        else
          Array(data).map { |row| row.is_a?(Hash) ? row.values : Array(row) }
        end
      end

      # Chartkick's toFloat: numbers and numeric strings; anything else is a gap (nil).
      def number(v)
        case v
        when nil, true, false then nil
        when Numeric then v.to_f
        else
          s = v.to_s.strip
          s.match?(/\A[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/i) ? s.to_f : nil
        end
      end

      def temporal?(v)
        v.is_a?(::Date) || v.is_a?(::Time) || (v.respond_to?(:to_time) && v.class.name == "ActiveSupport::TimeWithZone")
      end

      def date_string?(v)
        return false unless v.is_a?(String)

        s = v.strip
        s.match?(DATE_RE) || s.match?(MONTH_RE) || s.match?(TIME_RE)
      end

      def date_like?(v)
        temporal?(v) || date_string?(v)
      end

      # "number", "datetime" or "string" (chartkick's detectXType).
      def detect_xtype(entries, no_datetime: false, xmin: nil, xmax: nil)
        keys = entries.flat_map { |e| e.data.map(&:first) }
        if keys.empty?
          return (xmin || xmax) && [xmin, xmax].compact.all? { |v| date_like?(v) } ? "datetime" : "number"
        end
        return "number" if keys.all? { |k| k.is_a?(Numeric) }
        return "datetime" if !no_datetime && keys.all? { |k| date_like?(k) }

        "string"
      end

      # A Date, Time or TimeWithZone for a date-like key (numbers are epoch seconds).
      def to_time(v)
        return v if temporal?(v)
        return ::Time.at(v).utc if v.is_a?(Numeric)

        s = v.to_s.strip
        if (m = s.match(DATE_RE))
          ::Date.new(m[1].to_i, m[2].to_i, m[3].to_i)
        elsif (m = s.match(MONTH_RE))
          ::Date.new(m[1].to_i, m[2].to_i, 1)
        else
          zone = s.match?(/(?:Z|UTC|[+-]\d{2}:?\d{2})\z/i)
          t = ::Time.parse(s.sub(/\s*UTC\z/i, "Z"))
          zone ? t : ::Time.utc(t.year, t.month, t.day, t.hour, t.min, t.sec)
        end
      rescue ArgumentError
        nil
      end

      # Keys converted for the x type.
      def cast_x(v, xtype)
        case xtype
        when "number" then number(v)
        when "datetime" then to_time(v)
        else v
        end
      end

      # Sortable value for a cast key.
      def sort_key(v)
        if v.is_a?(::Date) && !v.is_a?(::DateTime)
          ::Time.utc(v.year, v.month, v.day).to_f
        elsif temporal?(v)
          v.to_time.to_f
        else
          v.to_f
        end
      end

      # All keys of all series, in first-seen order (sorted for numbers and dates),
      # with each series' values aligned to them (nil where a series has no value).
      def align(entries, xtype)
        index = {}
        keys = []
        entries.each do |e|
          e.data.each do |x, _|
            id = key_id(x, xtype)
            next if index.key?(id)

            index[id] = keys.length
            keys << x
          end
        end
        order = (0...keys.length).to_a
        if %w[number datetime].include?(xtype)
          order = order.sort_by { |i| [keys[i].nil? ? 1 : 0, keys[i].nil? ? 0 : sort_key(keys[i])] }
        end
        sorted_keys = order.map { |i| keys[i] }
        position = order.each_with_index.to_h { |orig, pos| [orig, pos] }
        rows = entries.map do |e|
          row = Array.new(sorted_keys.length)
          e.data.each { |x, y| row[position[index[key_id(x, xtype)]]] = number(y) }
          row
        end
        [sorted_keys, rows]
      end

      def key_id(x, xtype)
        case xtype
        when "datetime" then x.nil? ? nil : sort_key(x)
        when "number" then x
        else x.to_s
        end
      end

      # How far apart date keys are, for labels: :year, :month, :day, :hour or :minute.
      def time_unit(keys)
        times = keys.compact
        return :day if times.empty?
        return date_unit(times) if times.all? { |t| t.is_a?(::Date) && !t.is_a?(::DateTime) }

        ts = times.map { |t| t.is_a?(::Date) && !t.is_a?(::DateTime) ? ::Time.utc(t.year, t.month, t.day) : t }
        return :second unless ts.all? { |t| t.sec.zero? }
        return :minute unless ts.all? { |t| t.min.zero? }
        return :hour unless ts.all? { |t| t.hour.zero? }

        date_unit(ts)
      end

      def date_unit(ds)
        return :day unless ds.all? { |d| d.day == 1 }
        return :month unless ds.all? { |d| d.month == 1 }

        :year
      end

      # A short label for a date key at the given unit.
      def date_label(v, unit, span_years: 1)
        t = v
        case unit
        when :year then t.year.to_s
        when :month then t.strftime(span_years > 0 ? "%b %Y" : "%b")
        when :day then t.strftime(span_years > 0 ? "%b %-d, %Y" : "%b %-d")
        when :hour then t.strftime("%b %-d %-l %p").squeeze(" ")
        else t.strftime("%b %-d %H:%M")
        end
      end
    end
  end
end
