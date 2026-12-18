# frozen_string_literal: true

require "date"
require_relative "errors"

module Rbplot
  # Time zone adapters for date axes. Accepts nil (Rbplot.config.time_zone, else UTC),
  # an offset ("+05:30", "-08:00", or seconds), an ActiveSupport::TimeZone, or, when
  # ActiveSupport is loaded, a zone name such as "Asia/Kolkata" or "Pacific Time (US & Canada)".
  module TimeZones
    # Fixed UTC offset.
    class Fixed
      attr_reader :offset

      def initialize(offset)
        @offset = offset.to_i
      end

      def local(year, month, day, hour = 0, min = 0, sec = 0)
        Time.utc(year, month, day, hour, min, sec).to_f - @offset
      end

      def at(epoch)
        Time.at(epoch.to_f).getlocal(@offset)
      end

      def offset_at(_epoch)
        @offset
      end
    end

    # Wraps ActiveSupport::TimeZone (handles DST).
    class Named
      def initialize(zone)
        @zone = zone
      end

      def local(year, month, day, hour = 0, min = 0, sec = 0)
        @zone.local(year, month, day, hour, min, sec).to_f
      end

      def at(epoch)
        @zone.at(epoch.to_f)
      end

      def offset_at(epoch)
        at(epoch).utc_offset
      end
    end

    UTC = Fixed.new(0)

    module_function

    def resolve(tz = nil)
      tz = Rbplot.config.time_zone if tz.nil?
      case tz
      when nil then UTC
      when Fixed, Named then tz
      when Integer, Float then Fixed.new(tz)
      when /\A(?:UTC|Z|GMT)\z/i then UTC
      when /\A([+-])(\d{2}):?(\d{2})\z/
        sign = Regexp.last_match(1) == "-" ? -1 : 1
        Fixed.new(sign * (Regexp.last_match(2).to_i * 3600 + Regexp.last_match(3).to_i * 60))
      when String, Symbol
        zone = defined?(::ActiveSupport::TimeZone) ? ::ActiveSupport::TimeZone[tz.to_s] : nil
        raise InvalidStyleError, "Unknown time zone #{tz.inspect}. Use an offset like \"+05:30\" or load ActiveSupport for zone names." unless zone

        Named.new(zone)
      else
        return Named.new(tz) if tz.respond_to?(:local) && tz.respond_to?(:at)

        raise InvalidStyleError, "Unsupported time zone #{tz.inspect}"
      end
    end
  end
end
