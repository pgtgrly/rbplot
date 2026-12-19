# frozen_string_literal: true

require "date"
require "time"
require_relative "errors"

module Rbplot
  # Coordinate scale transformations mapping data values <-> normalized linear space.
  module Scale
    class Base
      attr_reader :name

      def transform(val)
        val.to_f
      end

      def inverse(val)
        val.to_f
      end

      def valid_value?(val)
        v = val.to_f
        v.finite?
      rescue StandardError
        false
      end
    end

    class Linear < Base
      def initialize
        @name = :linear
      end
    end

    class Log < Base
      attr_reader :base, :log_base

      def initialize(base: 10.0)
        raise InvalidStyleError, "Log scale base must be > 1" if base.to_f <= 1.0

        @name = :log
        @base = base.to_f
        @log_base = Math.log(@base)
      end

      def valid_value?(val)
        v = val.to_f
        v.finite? && v > 0.0
      rescue StandardError
        false
      end

      def transform(val)
        v = val.to_f
        raise InvalidDataError, "Log scale requires positive values, got #{val.inspect}" if v <= 0.0

        Math.log(v) / @log_base
      end

      def inverse(val)
        @base**val.to_f
      end
    end

    # Symmetric log scale: linear within [-linthresh, linthresh], logarithmic outside.
    class Symlog < Base
      attr_reader :base, :linthresh

      def initialize(base: 10.0, linthresh: 1.0)
        raise InvalidStyleError, "Symlog base must be > 1" if base.to_f <= 1.0
        raise InvalidStyleError, "Symlog linthresh must be > 0" if linthresh.to_f <= 0.0

        @name = :symlog
        @base = base.to_f
        @linthresh = linthresh.to_f
        @log_base = Math.log(@base)
      end

      def transform(val)
        v = val.to_f
        return v / @linthresh if v.abs <= @linthresh

        sign = v < 0 ? -1.0 : 1.0
        sign * (1.0 + Math.log(v.abs / @linthresh) / @log_base)
      end

      def inverse(val)
        v = val.to_f
        return v * @linthresh if v.abs <= 1.0

        sign = v < 0 ? -1.0 : 1.0
        sign * @linthresh * (@base**(v.abs - 1.0))
      end
    end

    # Date/Time scale converting Date / Time / DateTime to Unix epoch seconds.
    class DateTime < Base
      def initialize
        @name = :datetime
      end

      def self.temporal?(val)
        val.is_a?(::Time) || val.is_a?(::Date) || val.is_a?(::DateTime)
      end

      def self.to_epoch(val)
        case val
        when ::Time then val.to_f
        when ::DateTime then val.to_time.to_f
        when ::Date then ::Time.utc(val.year, val.month, val.day).to_f
        else val.to_f
        end
      end

      def transform(val)
        self.class.to_epoch(val)
      end

      def inverse(val)
        ::Time.at(val.to_f).utc
      end
    end

    def self.build(scale, **opts)
      return scale if scale.is_a?(Base)

      case scale.to_sym
      when :linear then Linear.new
      when :log then Log.new(**opts)
      when :symlog then Symlog.new(**opts)
      when :datetime, :date, :time then DateTime.new
      else
        raise InvalidStyleError, "Unknown scale #{scale.inspect}. Available: :linear, :log, :symlog, :datetime"
      end
    end
  end
end
