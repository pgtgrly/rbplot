# frozen_string_literal: true

require "date"

module Rbplot
  # Raised when a data source (OpenSearch, DuckDB) refuses a query or cannot be reached.
  class SourceError < Error; end

  # Charts over data that stays where it is. Each adapter asks the store for what the chart
  # can show at its pixel size (one bucket per pixel column for a line, one cell per pixel for
  # a density image), so the work on the Ruby side depends on the chart, not the row count.
  #
  #   os = Rbplot::Sources::OpenSearch.new("https://search.internal:9200", api_key: ENV["OS_KEY"])
  #   ax.plot_source(os.line(index: "metrics-*", time_field: "@timestamp", value_field: "cpu",
  #                          from: Time.now - 86_400, to: Time.now, pixels: 900))
  #   ax.datashade(os.points(index: "rides", geo_field: "pickup"))
  #
  #   duck = Rbplot::Sources::DuckDB.new
  #   ax.plot_source(duck.line("trips/*.parquet", time_field: :pickup_at, value_field: :fare,
  #                            from: Time.utc(2024), to: Time.utc(2025), agg: :m4))
  #
  # Results are plain Ruby objects (Series, Grid, Histogram, Bars) with arrays you can pass to
  # any plotting method yourself; Axes#plot_source draws them with sensible defaults.
  module Sources
    autoload :OpenSearch, File.expand_path("sources/opensearch", __dir__)
    autoload :DuckDB, File.expand_path("sources/duckdb", __dir__)

    # One line: x (Time or Numeric, bucket start), y (the aggregate), and when the aggregate
    # allows it the per-bucket envelope low/high (min and max of the raw values), so spikes
    # narrower than a pixel stay visible. count is the number of rows in each bucket.
    Series = Struct.new(:label, :x, :y, :low, :high, :count, :interval, keyword_init: true) do
      def envelope?
        !low.nil? && !high.nil?
      end

      # Rows that went into the series (sum of bucket counts).
      def rows
        count.sum
      end

      def length
        x.length
      end
    end

    # Bin edges and counts, as Axes#hist draws them (ax.hist(result) works directly).
    Histogram = Struct.new(:edges, :counts, :total, keyword_init: true) do
      def to_binned
        { edges: edges, counts: counts }
      end
    end

    # Category labels and values for a bar chart; other is the count outside the top labels.
    Bars = Struct.new(:labels, :values, :other, keyword_init: true)

    # Counts on a width x height pixel grid over xlim/ylim, row 0 at the top: the layout
    # Rbplot::SQL.bin2d returns and Axes#datashade shades. ax.datashade(grid) draws it,
    # resampling to the plot's pixel size if they differ.
    class Grid
      attr_reader :counts, :width, :height, :xlim, :ylim, :x_label, :y_label

      def initialize(counts, width:, height:, xlim:, ylim:, x_label: nil, y_label: nil)
        raise InvalidDataError, "grid needs width * height counts" unless counts.length == width * height

        @counts = counts
        @width = width
        @height = height
        @xlim = xlim.map(&:to_f)
        @ylim = ylim.map(&:to_f)
        @x_label = x_label
        @y_label = y_label
      end

      # Count in column i, row j (row 0 at the top).
      def [](i, j)
        @counts[j * @width + i]
      end

      def total
        @counts.sum
      end

      def max
        @counts.max || 0
      end

      def to_h
        { counts: @counts, width: @width, height: @height, xlim: @xlim, ylim: @ylim }
      end

      def datashade_bounds
        { xmin: @xlim[0], xmax: @xlim[1], ymin: @ylim[0], ymax: @ylim[1] }
      end

      # Counts for the requested pixel grid: the stored grid itself when it matches,
      # otherwise each target pixel takes the cell under its centre.
      def datashade_counts(xlim:, ylim:, width:, height:)
        return @counts.dup if width == @width && height == @height && close?(xlim, @xlim) && close?(ylim, @ylim)

        sdx = (@xlim[1] - @xlim[0]) / @width
        sdy = (@ylim[1] - @ylim[0]) / @height
        tdx = (xlim[1] - xlim[0]).to_f / width
        tdy = (ylim[1] - ylim[0]).to_f / height
        cols = Array.new(width) { |i| ((xlim[0] + (i + 0.5) * tdx - @xlim[0]) / sdx).floor }
        out = Array.new(width * height, 0)
        height.times do |j|
          sj = ((@ylim[1] - (ylim[1] - (j + 0.5) * tdy)) / sdy).floor
          next if sj.negative? || sj >= @height

          row = sj * @width
          cols.each_with_index do |si, i|
            out[j * width + i] = @counts[row + si] if si >= 0 && si < @width
          end
        end
        out
      end

      private

      def close?(a, b)
        a.zip(b).all? { |p, q| (p.to_f - q).abs <= 1e-9 * [p.to_f.abs, q.abs, 1.0].max }
      end
    end

    module_function

    # Draws any source result on ax: Series (line, with its min/max envelope as a band),
    # an Array of Series (one line each), Histogram, Bars, Grid or a lazy points source
    # (datashade). Keyword options go to the underlying plotting call.
    def draw(ax, result, envelope: true, envelope_alpha: 0.18, **opts)
      case result
      when Array
        raise InvalidDataError, "plot_source needs Series results in the array" unless result.all?(Series)

        result.map { |s| draw(ax, s, envelope: envelope, envelope_alpha: envelope_alpha, **opts) }
      when Series
        # Already one point per pixel: downsampling again would only lose the binning.
        line = ax.plot(result.x, result.y, label: opts.delete(:label) || result.label, downsample: false, **opts)
        if envelope && result.envelope?
          ax.fill_between(result.x, result.low, result.high, color: line.color, alpha: envelope_alpha,
                                                             linewidth: 0, gradient: false, zorder: 1)
        end
        line
      when Histogram then ax.hist(result, **opts)
      when Bars then ax.bar(result.labels, result.values, **opts)
      else
        return ax.datashade(result, **opts) if result.respond_to?(:datashade_counts)

        raise InvalidDataError, "plot_source cannot draw #{result.class}"
      end
    end

    # Milliseconds since the epoch for Time, Date, DateTime, ISO 8601 strings, or Numeric
    # seconds (Ruby's Time.at convention).
    def epoch_ms(value)
      case value
      when Time then (value.to_r * 1000).floor
      when DateTime then (value.to_time.to_r * 1000).floor
      when Date then Time.utc(value.year, value.month, value.day).to_i * 1000
      when Numeric
        raise InvalidDataError, "time bound must be finite" unless value.to_f.finite?

        (value.to_r * 1000).floor
      when String
        require "time"
        begin
          (Time.iso8601(value).to_r * 1000).floor
        rescue ArgumentError
          raise InvalidDataError, "time bound #{value.inspect} is not ISO 8601"
        end
      else
        return (value.to_time.to_r * 1000).floor if value.respond_to?(:to_time)

        raise InvalidDataError, "cannot read #{value.class} as a time bound"
      end
    end

    def time_at_ms(ms)
      Time.at(Rational(ms.to_i, 1000)).utc
    end

    def check_limits!(name, lim)
      unless lim.is_a?(Array) && lim.length == 2 && lim.all? { |v| v.is_a?(Numeric) && v.to_f.finite? } && lim[0] < lim[1]
        raise InvalidDataError, "#{name} must be [low, high] with low < high"
      end

      lim.map(&:to_f)
    end

    def check_count!(name, value, max)
      n = Integer(value, exception: false) if value.is_a?(Integer) || value.is_a?(String)
      n = value.to_i if value.is_a?(Float) && value.finite?
      raise InvalidDataError, "#{name} must be an integer from 1 to #{max}" unless n && n >= 1 && n <= max

      n
    end

    # Bins for bins: :auto, as Rbplot::SQL.histogram picks them.
    def auto_bins(rows)
      [(Math.log2([rows, 1].max).ceil + 1), 5].max.clamp(5, 40)
    end
  end
end
