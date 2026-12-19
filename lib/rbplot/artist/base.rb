# frozen_string_literal: true

require_relative "../color"
require_relative "../errors"

module Rbplot
  module Artist
    # Supported line styles (mapped to SVG / PDF / PNG stroke dash arrays)
    LINE_STYLES = {
      solid: nil,
      "-" => nil,
      dashed: "6,4",
      "--" => "6,4",
      dotted: "2,3",
      ":" => "2,3",
      dashdot: "6,3,2,3",
      dashed_dotted: "6,3,2,3",
      "-." => "6,3,2,3",
      long_dash: "10,4",
      long_short_dash: "10,3,4,3",
      spaced_dash: "6,6",
      spaced_dot: "2,6",
      double_dot: "2,2,2,6",
      triple_dot: "2,2,2,2,2,6",
      dash_2_dot: "6,3,2,3,2,3",
      dash_3_dot: "6,3,2,3,2,3,2,3",
      none: :none,
      "" => :none
    }.freeze

    # Supported marker shapes (canonical symbols + Matplotlib 1-char shorthands)
    MARKER_SHAPES = {
      circle: :circle,
      solid_circle: :solid_circle,
      "o" => :solid_circle,
      dot: :dot,
      "." => :dot,
      square: :square,
      solid_square: :solid_square,
      "s" => :solid_square,
      triangle_up: :triangle_up,
      solid_tri_up: :solid_tri_up,
      "^" => :solid_tri_up,
      triangle_down: :triangle_down,
      solid_tri_down: :solid_tri_down,
      "v" => :solid_tri_down,
      solid_tri_left: :solid_tri_left,
      "<" => :solid_tri_left,
      solid_tri_right: :solid_tri_right,
      ">" => :solid_tri_right,
      diamond: :diamond,
      solid_diamond: :solid_diamond,
      "D" => :solid_diamond,
      "d" => :diamond,
      plus: :plus,
      "+" => :plus,
      cross: :diagonal_cross,
      diagonal_cross: :diagonal_cross,
      "x" => :diagonal_cross,
      "X" => :diagonal_cross,
      asterisk: :asterisk,
      star: :star,
      solid_star: :solid_star,
      "*" => :solid_star,
      none: nil,
      "" => nil
    }.freeze

    module StyleParser
      module_function

      def normalize_linestyle(style)
        return nil if style.nil? || style == :default

        key = style.is_a?(String) && LINE_STYLES.key?(style) ? style : style.to_sym
        unless LINE_STYLES.key?(key)
          raise InvalidStyleError, "Unknown line style: #{style.inspect}"
        end

        LINE_STYLES[key]
      end

      def normalize_marker(marker)
        return nil if marker.nil? || marker == :default || marker == :none || marker == ""

        key = marker.is_a?(String) && MARKER_SHAPES.key?(marker) ? marker : marker.to_sym
        unless MARKER_SHAPES.key?(key)
          raise InvalidStyleError, "Unknown marker type: #{marker.inspect}"
        end

        MARKER_SHAPES[key]
      end

      # Parses Matplotlib format strings like "r--o", "b-", "k:", "g^", "C1-.".
      def parse_fmt(fmt)
        return {} if fmt.nil? || fmt.empty?

        s = fmt.to_s.dup
        opts = {}

        # Extract line style (check 2-char styles first)
        ["--", "-.", "-", ":"].each do |ls|
          next unless s.include?(ls)

          opts[:linestyle] = ls
          s = s.sub(ls, "")
          break
        end

        # Extract C0..C9 color code
        if (m = s.match(/C[0-9]/))
          opts[:color] = m[0].to_sym
          s = s.sub(m[0], "")
        else
          # Extract single-letter color
          %w[b g r c m y k w].each do |c|
            next unless s.include?(c)

            opts[:color] = c.to_sym
            s = s.sub(c, "")
            break
          end
        end

        # Remaining char may be a marker
        unless s.empty?
          if MARKER_SHAPES.key?(s)
            opts[:marker] = MARKER_SHAPES[s]
          else
            raise InvalidStyleError, "Unrecognized format string token #{s.inspect} in #{fmt.inspect}"
          end
        end

        opts
      end
    end

    # Base class for all drawable elements in the scene graph.
    class Base
      attr_accessor :zorder, :visible, :alpha, :label, :clip_on
      # The Axes call that created this artist ({ method:, args:, kwargs: }), or :replayed
      # when an earlier artist's call recreates it. Used for lossless Chart Spec export.
      attr_accessor :source_call
      # Interactive HTML only: tooltip text and click-through link per point. Each is a
      # String template (%{x}, %{y}, %{label}) or a Proc called with (x, y, label).
      attr_accessor :tooltip_template, :href

      def initialize(zorder: 2, visible: true, alpha: 1.0, label: nil, clip_on: true)
        @zorder = zorder
        @visible = visible
        @alpha = alpha.to_f.clamp(0.0, 1.0)
        @label = label
        @clip_on = clip_on
      end

      def data_bounds
        nil
      end

      # Columns at least this long have their bounds cached between calls (each render
      # asks several times, and every ask is a pass over the data).
      BOUNDS_CACHE_MIN = 20_000

      # Data.xy_bounds(xs, ys), cached for big columns. The cache is keyed on the arrays,
      # their lengths and a sample of their values, so appending or editing points through
      # the series' arrays still gets fresh bounds.
      def cached_xy_bounds(xs, ys)
        return Data.xy_bounds(xs, ys) if xs.length < BOUNDS_CACHE_MIN

        key = bounds_cache_key(xs, ys)
        if @bounds_cache && @bounds_cache[0].length == key.length &&
           @bounds_cache[0].each_with_index.all? { |v, i| v.equal?(key[i]) || v == key[i] }
          return @bounds_cache[1]
        end

        bounds = Data.xy_bounds(xs, ys)
        @bounds_cache = [key, bounds]
        bounds
      end

      private

      def bounds_cache_key(xs, ys)
        key = [xs.object_id, ys.object_id, xs.length, ys.length]
        [xs, ys].each do |col|
          last = col.length - 1
          17.times { |k| key << col[last * k / 16] }
        end
        key
      end

      public

      def legend_entries
        []
      end

      def draw(_renderer, _transform)
        raise NotImplementedError
      end
    end
  end
end
