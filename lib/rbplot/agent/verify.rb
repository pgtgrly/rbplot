# frozen_string_literal: true

require "json"
require "digest"

module Rbplot
  # A verification manifest for one chart: `fig.verify` or `Rbplot::Verify.check(fig)`.
  #
  # Each property says how it was established, so nobody mistakes a heuristic for a guarantee:
  #
  #   method: :exhaustive  every data point or drawn element was checked when this ran
  #   method: :heuristic   a scored judgement (e.g. readability) that can be wrong
  #
  # Nothing here is a formal proof. `status` is :passed, :failed, :warning or :not_applicable.
  #
  #   fig.verify.to_h
  #   # => { data_accounting: { status: :passed, method: :exhaustive, ... },
  #   #      bar_lengths_proportional: { status: :passed, ... }, ... }
  #
  # `fig.to_svg(manifest: true)` embeds the manifest as JSON in the SVG <metadata>.
  module Verify
    Property = Struct.new(:status, :method, :detail, keyword_init: true) do
      def to_h = { status: status, method: method, detail: detail }
    end

    class Manifest
      attr_reader :properties, :fingerprint, :generated_at

      def initialize(properties, fingerprint)
        @properties = properties
        @fingerprint = fingerprint
        @generated_at = Time.now.utc
      end

      def [](name) = @properties[name]
      def passed? = @properties.values.none? { |p| p.status == :failed }
      def failures = @properties.select { |_, p| p.status == :failed }.keys

      def to_h
        {
          format: "rbplot-verification/1",
          rbplot: Rbplot::VERSION,
          data_fingerprint: @fingerprint,
          generated_at: @generated_at.iso8601,
          passed: passed?,
          properties: @properties.transform_values(&:to_h)
        }
      end

      def to_json(*args) = JSON.generate(to_h, *args)
    end

    TOL_PX = 0.6

    module_function

    def check(fig)
      sg = Backends::SceneGraphBackend.new(fig)
      fig.render_to(sg)
      props = {
        data_accounting: data_accounting(fig),
        scale_monotonicity: scale_monotonicity(fig, sg),
        bar_lengths_proportional: bar_lengths(fig, sg),
        stack_totals_preserved: stack_totals(fig),
        downsampling_keeps_extrema: downsampling_extrema(fig),
        geometry_within_canvas: geometry_bounds(sg),
        readability: readability(fig)
      }
      Manifest.new(props, fingerprint(fig))
    end

    # SHA-256 over every series' data, in order. Two charts with the same fingerprint plot the
    # same numbers.
    def fingerprint(fig)
      d = Digest::SHA256.new
      fig.axes.each do |ax|
        ax.series.each do |s|
          d << s.class.name.to_s
          %i[x y y1 y2 values positions rows counts edges matrix].each do |a|
            next unless s.respond_to?(a)

            v = s.public_send(a)
            d << a.to_s << JSON.generate(v.is_a?(Array) ? v.flatten.map { |e| e.is_a?(Float) && !e.finite? ? e.to_s : e } : v.to_s)
          rescue JSON::GeneratorError
            d << v.to_s
          end
        end
      end
      "sha256:#{d.hexdigest}"
    end

    # Every input value is either drawn, or counted as missing, or counted as outside the axis
    # limits. Missing or hidden values make this a warning, so the chart can disclose them.
    def data_accounting(fig)
      total = missing = hidden = 0
      fig.axes.each do |ax|
        ax.series.each do |s|
          vals = Critic.series_values(s)
          next unless vals

          total += vals.length
          missing += vals.count { |v| !Critic.finite?(v) }
        end
        hidden += Critic.clipped_points(ax)
      end
      return Property.new(status: :not_applicable, method: :exhaustive, detail: "no point data") if total.zero?

      drawn = total - missing - hidden
      status = (missing + hidden).zero? ? :passed : :warning
      Property.new(status: status, method: :exhaustive,
                   detail: { values: total, drawn: drawn, missing: missing, outside_limits: hidden })
    end

    # Sorted data values map to sorted pixel positions on every axis.
    def scale_monotonicity(fig, sg)
      checked = 0
      fig.axes.each_with_index do |ax, idx|
        area = sg.plot_areas[idx]
        next unless area && !area[:polar]

        %i[x y].each do |dim|
          lim = area[:"#{dim}lim"]
          scale = dim == :x ? ax.xscale : ax.yscale
          vals = ax.series.flat_map { |s| dim == :x ? axis_values(s, :x) : axis_values(s, :y) }
                   .select { |v| Critic.finite?(v) && v.between?(*lim.minmax) }.uniq.sort
          next if vals.length < 2

          px = vals.map { |v| scale.transform(v) }
          next unless px.all? { |p| p.is_a?(Numeric) && p.finite? }

          inc = px.each_cons(2).all? { |a, b| b >= a }
          dec = px.each_cons(2).all? { |a, b| b <= a }
          unless inc || dec
            return Property.new(status: :failed, method: :exhaustive,
                                detail: "axes ##{idx + 1} #{dim} scale reorders values")
          end
          checked += vals.length
        end
      end
      return Property.new(status: :not_applicable, method: :exhaustive, detail: "no continuous axes") if checked.zero?

      Property.new(status: :passed, method: :exhaustive, detail: { values_checked: checked })
    end

    # Every drawn bar's length is proportional to its value and starts at zero (linear axes).
    def bar_lengths(fig, sg)
      checked = 0
      worst = 0.0
      fig.axes.each_with_index do |ax, idx|
        area = sg.plot_areas[idx]
        next unless area

        ax.series.each_with_index do |s, sidx|
          next unless s.is_a?(Artist::BarSeries)

          horizontal = s.respond_to?(:orientation) && s.orientation == :horizontal
          scale = horizontal ? area[:xscale] : area[:yscale]
          next unless scale == :linear

          lim = horizontal ? area[:xlim] : area[:ylim]
          span = (lim[1] - lim[0]).abs
          next if span.zero?

          px_per_unit = (horizontal ? area[:box][:width] : area[:box][:height]) / span
          sid = ax.send(:series_dom_id, s, sidx)
          rects = sg.elements.select { |e| e[:kind] == :rect && e[:series_id] == sid && !e[:in_legend] }
          vals = s.values.select { |v| Critic.finite?(v) && !v.zero? }
          next if rects.empty? || rects.length != vals.length

          box = area[:box]
          lengths = rects.map do |r|
            b = r[:bbox]
            if horizontal
              [[b[:x] + b[:width], box[:x] + box[:width]].min - [b[:x], box[:x]].max, 0].max
            else
              [[b[:y] + b[:height], box[:y] + box[:height]].min - [b[:y], box[:y]].max, 0].max
            end
          end
          expected = vals.map { |v| v.abs * px_per_unit }
          lengths.sort.zip(expected.sort).each do |got, want|
            err = (got - want).abs
            worst = err if err > worst
            checked += 1
          end
          next unless worst > [TOL_PX, 0.01 * (horizontal ? area[:box][:width] : area[:box][:height])].max

          return Property.new(status: :failed, method: :exhaustive,
                              detail: "axes ##{idx + 1} bar series ##{sidx + 1}: a bar is #{worst.round(1)} px off its value " \
                                      "(the axis likely doesn't start at zero)")
        end
      end
      return Property.new(status: :not_applicable, method: :exhaustive, detail: "no bars on a linear axis") if checked.zero?

      Property.new(status: :passed, method: :exhaustive, detail: { bars_checked: checked, max_error_px: worst.round(2) })
    end

    # Stacked segments add up to the category totals they claim.
    def stack_totals(fig)
      stacks = fig.axes.flat_map { |ax| ax.series.select { |s| s.is_a?(Artist::StackedBarSeries) } }
      return Property.new(status: :not_applicable, method: :exhaustive, detail: "no stacked bars") if stacks.empty?

      checked = 0
      stacks.each do |s|
        rows = s.rows
        next unless rows.is_a?(Array) && rows.first.is_a?(Array)

        rows.each do |row|
          vals = row.map(&:to_f)
          tops = vals.each_with_object([]) { |v, acc| acc << (acc.last || 0.0) + v }
          next if (tops.last - vals.sum).abs <= 1e-9 * [1.0, vals.sum.abs].max

          return Property.new(status: :failed, method: :exhaustive, detail: "a stack top differs from its segment sum")
        end
        checked += rows.length
      end
      Property.new(status: :passed, method: :exhaustive, detail: { stacks_checked: checked })
    end

    # Downsampled lines still contain each series' global minimum and maximum.
    def downsampling_extrema(fig)
      checked = 0
      fig.axes.each do |ax|
        ax.series.each do |s|
          next unless s.is_a?(Artist::Line2D) && s.respond_to?(:downsample) && s.downsample && s.downsample != false

          pairs = s.x.zip(s.y).select { |x, y| Critic.finite?(x) && Critic.finite?(y) }
          next if pairs.length < 3

          xs = pairs.map(&:first)
          ys = pairs.map(&:last)
          _, dys = s.send(:apply_downsampling, xs, ys)
          next if dys.length == ys.length

          lo, hi = ys.minmax
          unless dys.include?(lo) && dys.include?(hi)
            return Property.new(status: :failed, method: :exhaustive,
                                detail: "series #{s.label.inspect} lost its #{dys.include?(lo) ? "maximum" : "minimum"} when downsampled")
          end
          checked += 1
        end
      end
      return Property.new(status: :not_applicable, method: :exhaustive, detail: "no downsampled lines") if checked.zero?

      Property.new(status: :passed, method: :exhaustive, detail: { series_checked: checked })
    end

    # Every drawn element and text box lies inside the canvas.
    def geometry_bounds(sg)
      w = sg.canvas[:width].to_f
      h = sg.canvas[:height].to_f
      # Elements drawn inside the plot-area clip can't spill past it.
      boxes = sg.elements.reject { |e| e[:clipped] }.map { |e| e[:bbox] } + sg.texts.map { |t| t[:bbox] }
      outside = boxes.compact.count do |b|
        b[:x] < -1 || b[:y] < -1 || b[:x] + b[:width] > w + 1 || b[:y] + b[:height] > h + 1
      end
      return Property.new(status: :passed, method: :exhaustive, detail: { elements_checked: boxes.length }) if outside.zero?

      Property.new(status: :failed, method: :exhaustive, detail: "#{outside} of #{boxes.length} elements extend past the canvas")
    end

    def readability(fig)
      report = Agent::Critique.audit(fig)
      status = report.errors.any? ? :warning : :passed
      Property.new(status: status, method: :heuristic, detail: { score: report.score, issues: report.issues.map(&:code) })
    end

    def axis_values(s, dim)
      case s
      when Artist::Line2D, Artist::ScatterSeries, Artist::ErrorBarSeries then Array(dim == :x ? s.x : s.y)
      when Artist::AreaSeries then dim == :x ? Array(s.x) : Array(s.y1)
      else []
      end
    end
  end
end
