# frozen_string_literal: true

require_relative "../../scale"
require_relative "../../ticker"

module Rbplot
  class Axes
    # Immutable Cartesian coordinate transform snapshot created fresh on every render.
    class Transform
      attr_reader :plot_box, :xlim, :ylim, :xscale, :yscale, :theme, :xformatter, :yformatter, :time_zone

      def initialize(plot_box:, xlim:, ylim:, xscale:, yscale:, theme:,
                     xformatter: :auto, yformatter: :auto, x_label_map: nil, time_zone: nil)
        @plot_box = plot_box
        @xlim = xlim
        @ylim = ylim
        @xscale = xscale
        @yscale = yscale
        @theme = theme
        @xformatter = xformatter
        @yformatter = yformatter
        @x_label_map = x_label_map
        @time_zone = time_zone

        @tx_min = @xscale.transform(@xlim[0])
        @tx_max = @xscale.transform(@xlim[1])
        @ty_min = @yscale.transform(@ylim[0])
        @ty_max = @yscale.transform(@ylim[1])
        # A span is empty only relative to the values' size, so data around 1e-27 still has one.
        @tx_span = flat?(@tx_min, @tx_max) ? 1.0 : (@tx_max - @tx_min)
        @ty_span = flat?(@ty_min, @ty_max) ? 1.0 : (@ty_max - @ty_min)
      end

      def polar?
        false
      end

      # [tx_min, tx_span, ty_min, ty_span] when both axes are plain linear: lets native
      # code apply data_to_px itself with the same arithmetic.
      def linear_params
        return nil unless @xscale.instance_of?(Scale::Linear) && @yscale.instance_of?(Scale::Linear)

        [@tx_min.to_f, @tx_span.to_f, @ty_min.to_f, @ty_span.to_f]
      end

      # [tx_min, tx_span, ty_min, ty_span] in transformed (scale) space, for any scales.
      def axis_params
        [@tx_min.to_f, @tx_span.to_f, @ty_min.to_f, @ty_span.to_f]
      end

      def three_d?
        false
      end

      def valid_point?(x, y)
        @xscale.valid_value?(x) && @yscale.valid_value?(y)
      end

      def flat?(lo, hi)
        span = (hi - lo).abs
        !span.finite? || span.zero? || span <= 1e-12 * [lo.abs, hi.abs].max
      end

      def data_to_px(x, y)
        nx = (@xscale.transform(x) - @tx_min) / @tx_span
        ny = (@yscale.transform(y) - @ty_min) / @ty_span
        [
          @plot_box[:x] + nx * @plot_box[:width],
          @plot_box[:y] + @plot_box[:height] - ny * @plot_box[:height]
        ]
      end

      def format_x(val)
        return @x_label_map[val.to_f] if @x_label_map&.key?(val.to_f)

        if @xscale.is_a?(Scale::DateTime)
          Ticker.format_datetime(val, (@xlim[1] - @xlim[0]).abs, tz: @time_zone)
        elsif @xscale.is_a?(Scale::Log)
          Ticker.format_log(val, base: @xscale.base)
        else
          Ticker.format_number(val, style: @xformatter)
        end
      end

      def format_y(val)
        if @yscale.is_a?(Scale::Log)
          Ticker.format_log(val, base: @yscale.base)
        else
          Ticker.format_number(val, style: @yformatter)
        end
      end
    end

    # Immutable Polar coordinate transform `(theta_radians, r) -> (px, py)`.
    class PolarTransform
      attr_reader :plot_box, :cx, :cy, :max_r_px, :rlim, :theme, :xlim, :ylim, :xscale, :yscale

      def initialize(plot_box:, rlim:, theta_offset: 0.0, theta_direction: 1,
                     theme:, rformatter: :auto, theta_label_map: nil)
        @plot_box = plot_box
        @cx = plot_box[:x] + plot_box[:width] / 2.0
        @cy = plot_box[:y] + plot_box[:height] / 2.0
        @max_r_px = [plot_box[:width], plot_box[:height]].min * 0.42
        @rlim = [rlim[0].to_f, rlim[1].to_f]
        @rspan = (@rlim[1] - @rlim[0]).abs < 1e-12 ? 1.0 : (@rlim[1] - @rlim[0])
        @theta_offset = theta_offset.to_f
        @theta_direction = theta_direction >= 0 ? 1.0 : -1.0
        @theme = theme
        @rformatter = rformatter
        @theta_label_map = theta_label_map
        @xlim = [0.0, 2.0 * Math::PI]
        @ylim = @rlim
        @xscale = Scale::Linear.new
        @yscale = Scale::Linear.new
      end

      def polar?
        true
      end

      def three_d?
        false
      end

      def valid_point?(theta, r)
        theta.to_f.finite? && r.to_f.finite?
      end

      def theta_to_screen_rad(theta)
        @theta_offset + @theta_direction * theta.to_f
      end

      def theta_to_screen_deg(theta)
        theta_to_screen_rad(theta) * 180.0 / Math::PI
      end

      def radius_to_px(r)
        ((r.to_f - @rlim[0]) / @rspan).clamp(0.0, 1.5) * @max_r_px
      end

      def data_to_px(theta, r)
        rad = theta_to_screen_rad(theta)
        rp = radius_to_px(r)
        [@cx + Math.cos(rad) * rp, @cy - Math.sin(rad) * rp]
      end

      def format_x(theta)
        deg = (theta.to_f * 180.0 / Math::PI).round
        return @theta_label_map[deg] if @theta_label_map&.key?(deg)

        "#{deg}\u00b0"
      end

      def format_y(r)
        Ticker.format_number(r, style: @rformatter)
      end
    end
  end
end
